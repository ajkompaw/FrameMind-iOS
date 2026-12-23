#!/usr/bin/env python3
"""Reproduces the Unsplash Lite aggregate statistics used by FrameMind.

Requirements (optional; not needed to build the iOS app):
    pip install duckdb pillow

What it does:
  1. Queries the public Hugging Face Parquet mirror of the Unsplash Lite 1.4.0
     dataset (25,000 photos) for EXIF, dimensions and captions. No images are
     downloaded in this pass.
  2. Downloads 128px thumbnails for a small top-downloaded slice per theme
     (64 per slice) and computes aggregate luma / contrast / saturation /
     warmth. Thumbnails are processed in memory and never written to disk.
  3. Prints a JSON object with the aggregates.

The bundled file `FrameMind/Resources/Knowledge/photographer_knowledge.json`
contains the values produced by this analysis. See DATA_PROVENANCE.md.
"""
from __future__ import annotations

import colorsys
import io
import json
import re
import statistics
import urllib.request
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed

PARQUET_URLS = [
    f"https://huggingface.co/datasets/1aurent/unsplash-lite/resolve/main/data/train-0000{i}-of-00003.parquet"
    for i in range(3)
]

THEMES = {
    "golden_hour": r"golden hour|sunset|sunrise|dusk|dawn",
    "portrait": r"\bportrait\b|\bwoman\b|\bman\b|\bgirl\b|\bboy\b|\bperson\b|\bmodel\b|\bcouple\b|\bfamily\b|\bpeople\b",
    "night": r"\bnight\b|\bnighttime\b|\bdark\b|\bevening\b|\bmidnight\b|\bstars\b",
    "street": r"\bstreet\b|\balley\b|\bcity\b|\burban\b|\bcrosswalk\b",
    "minimal": r"\bminimal(ist)?\b|\bsimple\b|\bclean\b|\bwhite background\b|\bnegative space\b",
}


def parse_float(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def shutter_seconds(value):
    if value is None:
        return None
    text = str(value).strip()
    try:
        if "/" in text:
            numerator, denominator = text.split("/", 1)
            return float(numerator) / float(denominator)
        return float(text)
    except (ValueError, ZeroDivisionError):
        return None


def query_metadata(con):
    query = """
        SELECT photo.id, photo.image_url, photo.description, photo.aspect_ratio,
               exif.iso, exif.aperture_value, exif.focal_length, exif.exposure_time,
               stats.downloads
        FROM read_parquet($1)
    """
    rows = con.execute(query, [PARQUET_URLS]).fetchall()
    columns = [
        "id", "image_url", "description", "aspect_ratio", "iso",
        "aperture", "focal_length", "exposure_time", "downloads",
    ]
    return [dict(zip(columns, row)) for row in rows]


def summarize_exif(rows):
    def numeric(field, limit=100_000):
        values = [parse_float(row[field]) for row in rows]
        return [v for v in values if v is not None and 0 < v < limit]

    total = len(rows)
    ratios = [row["aspect_ratio"] for row in rows if row["aspect_ratio"] is not None]
    focal = numeric("focal_length")
    aperture = numeric("aperture")
    iso = numeric("iso")
    summary = {
        "photos": total,
        "photosWithFocalLength": len(focal),
        "photosWithAperture": len(aperture),
        "photosWithISO": len(iso),
        "portraitOrientationShare": round(sum(1 for r in ratios if r < 0.9) / total, 4),
        "landscapeShare": round(sum(1 for r in ratios if r > 1.1) / total, 4),
        "squareShare": round(sum(1 for r in ratios if 0.9 <= r <= 1.1) / total, 4),
        "medianFocalLengthMM": statistics.median(focal),
        "medianAperture": statistics.median(aperture),
        "medianISO": statistics.median(iso),
    }
    for theme, pattern in THEMES.items():
        regex = re.compile(pattern, re.I)
        subset = [row for row in rows if row["description"] and regex.search(row["description"])]
        summary[f"{theme}Count"] = len(subset)
    return summary


def fetch_thumbnail(url):
    from PIL import Image

    request = urllib.request.Request(
        url + "?w=128&q=55&fm=jpg&fit=max",
        headers={"User-Agent": "FrameMind-knowledge-builder/1.0"},
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        raw = response.read()
    return Image.open(io.BytesIO(raw)).convert("RGB")


def analyze_image(image):
    image = image.resize((64, 64))
    pixels = list(image.getdata())
    count = len(pixels)
    lumas = []
    saturations = []
    warmth = []
    rgb = [0.0, 0.0, 0.0]
    for red, green, blue in pixels:
        rgb[0] += red
        rgb[1] += green
        rgb[2] += blue
        luma = (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255.0
        lumas.append(luma)
        _, saturation, value = colorsys.rgb_to_hsv(red / 255, green / 255, blue / 255)
        if value > 0.08:
            saturations.append(saturation)
        warmth.append((red - blue) / 255.0)
    mean_luma = sum(lumas) / count
    contrast = (sum((x - mean_luma) ** 2 for x in lumas) / count) ** 0.5
    return {
        "luma": mean_luma,
        "contrast": contrast,
        "saturation": sum(saturations) / max(1, len(saturations)),
        "warmth": sum(warmth) / count,
    }


def tone_slice(rows, limit=64):
    subset = sorted(rows, key=lambda row: row["downloads"] or 0, reverse=True)[:limit]

    def job(row):
        try:
            return analyze_image(fetch_thumbnail(row["image_url"]))
        except Exception:
            return None

    results = []
    with ThreadPoolExecutor(max_workers=8) as pool:
        futures = [pool.submit(job, row) for row in subset]
        for future in as_completed(futures):
            value = future.result()
            if value is not None:
                results.append(value)
    if not results:
        return {"samples": 0}
    return {
        "samples": len(results),
        "meanLuma": round(statistics.mean(item["luma"] for item in results), 4),
        "medianContrast": round(statistics.median(item["contrast"] for item in results), 4),
        "medianSaturation": round(statistics.median(item["saturation"] for item in results), 4),
        "medianWarmth": round(statistics.median(item["warmth"] for item in results), 4),
    }


def main():
    try:
        import duckdb
    except ImportError as error:
        raise SystemExit("Install duckdb and pillow first: pip install duckdb pillow") from error

    connection = duckdb.connect()
    connection.execute("INSTALL httpfs")
    connection.execute("LOAD httpfs")
    rows = query_metadata(connection)

    output = {"exif": summarize_exif(rows), "tone": {}}
    output["tone"]["popular_overall"] = tone_slice(rows, 80)
    for theme, pattern in THEMES.items():
        regex = re.compile(pattern, re.I)
        subset = [row for row in rows if row["description"] and regex.search(row["description"])]
        output["tone"][theme] = tone_slice(subset, 64)

    print(json.dumps(output, indent=2))


if __name__ == "__main__":
    main()
