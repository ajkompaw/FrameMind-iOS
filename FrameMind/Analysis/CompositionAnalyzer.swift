import CoreGraphics
import CoreVideo
import Foundation

/// Reads photographic composition from the same luma grid used for metering:
/// Sobel edges, a small Hough transform for leading lines, their least-squares
/// vanishing point, mirror symmetry, natural framing, the open side and the brightest
/// side. Everything is computed on-device and is cheap enough for the live loop.
struct CompositionAnalyzer: Sendable {
    static let thetaSteps = 36          // 5 degree bins
    static let maxLines = 4
    static let maxPeaks = 48

    func analyze(
        pixelBuffer: CVPixelBuffer,
        subjectBox: VisionRect?,
        labels: [SceneLabel] = []
    ) -> CompositionInfo {
        let columns = LightingAnalyzer.gridColumns
        let rows = LightingAnalyzer.gridRows
        let grid = LightingAnalyzer.sampleLumaGrid(pixelBuffer: pixelBuffer, columns: columns, rows: rows)
        return Self.analyze(grid: grid, columns: columns, rows: rows, subjectBox: subjectBox, labels: labels)
    }

    // MARK: - Pure analysis (unit-testable)

    static func analyze(
        grid: [Double],
        columns: Int,
        rows: Int,
        subjectBox: VisionRect?,
        labels: [SceneLabel] = []
    ) -> CompositionInfo {
        guard columns >= 8, rows >= 8, grid.count == columns * rows else {
            return .neutral
        }

        let brightest = brightestPoint(in: grid, columns: columns, rows: rows)
        let brightestSideValue = brightestSide(in: grid, columns: columns, rows: rows)
        let shadow = shadowProfile(in: grid, columns: columns, rows: rows)
        let lines = leadingLines(in: grid, columns: columns, rows: rows)
        let vanishing = vanishingPoint(from: lines, columns: columns, rows: rows)
        let symmetry = symmetryScore(in: grid, columns: columns, rows: rows)
        let naturalFrame = hasNaturalFrame(
            grid: grid,
            columns: columns,
            rows: rows,
            labels: labels
        )

        let openSide: OpenSide
        let onThird: Bool
        if let box = subjectBox {
            let cx = Double(box.midX)
            if cx < 0.42 {
                openSide = .right
            } else if cx > 0.58 {
                openSide = .left
            } else {
                openSide = .center
            }
            onThird = abs(cx - 1.0 / 3.0) < 0.055 || abs(cx - 2.0 / 3.0) < 0.055
        } else {
            openSide = .center
            onThird = false
        }

        let axis: Double? = symmetry >= 0.72 ? 0.5 : nil

        var score = 0.52
        if !lines.isEmpty { score += 0.10 }
        if vanishing != nil { score += 0.10 }
        if symmetry >= 0.72 { score += 0.06 }
        if onThird { score += 0.10 }
        if naturalFrame { score += 0.08 }
        if openSide != .center { score += 0.04 }
        score = clamp(score, 0, 1)

        let summary = makeSummary(
            lines: lines,
            vanishingPoint: vanishing,
            symmetry: symmetry,
            naturalFrame: naturalFrame,
            openSide: openSide,
            brightestSide: brightestSideValue,
            shadowCoverage: shadow.coverage,
            shadowSide: shadow.side
        )

        return CompositionInfo(
            leadingLines: lines,
            vanishingPoint: vanishing,
            symmetryScore: symmetry,
            symmetryAxisX: axis,
            hasNaturalFrame: naturalFrame,
            openSide: openSide,
            brightestPoint: brightest,
            shadowCoverage: shadow.coverage,
            detectedShadowSide: shadow.side,
            brightestSide: brightestSideValue,
            subjectOnThird: onThird,
            score: score,
            summary: summary
        )
    }

    // MARK: - Brightest side

    static func brightestPoint(in grid: [Double], columns: Int, rows: Int) -> CGPoint {
        let radius = 2
        var bestValue = -Double.infinity
        var bestX = columns / 2
        var bestY = rows / 2
        // Search the central 86% so blown-out corners do not win every frame.
        let xRange = max(1, columns / 8)..<max(2, columns - columns / 8)
        let yRange = max(1, rows / 8)..<max(2, rows - rows / 8)
        for y in yRange {
            for x in xRange {
                var sum = 0.0
                var count = 0.0
                for dy in -radius...radius {
                    let yy = y + dy
                    guard yy >= 0, yy < rows else { continue }
                    for dx in -radius...radius {
                        let xx = x + dx
                        guard xx >= 0, xx < columns else { continue }
                        sum += grid[yy * columns + xx]
                        count += 1
                    }
                }
                let value = sum / max(count, 1)
                if value > bestValue {
                    bestValue = value
                    bestX = x
                    bestY = y
                }
            }
        }
        // Grid row 0 is the top of the frame; Vision's origin is bottom-left.
        return CGPoint(
            x: (Double(bestX) + 0.5) / Double(columns),
            y: 1.0 - (Double(bestY) + 0.5) / Double(rows)
        )
    }

    static func shadowProfile(in grid: [Double], columns: Int, rows: Int) -> (coverage: Double, side: OpenSide) {
        guard columns > 2, rows > 2, grid.count == columns * rows else { return (0, .center) }
        let mean = grid.reduce(0, +) / Double(grid.count)
        let threshold = max(0.06, mean - 0.16)
        var darkCount = 0
        for value in grid where value < threshold {
            darkCount += 1
        }
        let coverage = Double(darkCount) / Double(grid.count)

        // Cast shadows usually sit in the lower half of the frame; compare the lower
        // left and right quadrants to detect which side they fall toward.
        let midColumn = columns / 2
        let startRow = rows / 2
        var leftSum = 0.0, leftCount = 0.0, rightSum = 0.0, rightCount = 0.0
        for row in startRow..<rows {
            let offset = row * columns
            for column in 0..<midColumn {
                leftSum += grid[offset + column]
                leftCount += 1
            }
            for column in midColumn..<columns {
                rightSum += grid[offset + column]
                rightCount += 1
            }
        }
        let left = leftSum / max(leftCount, 1)
        let right = rightSum / max(rightCount, 1)
        let side: OpenSide
        if left < right - 0.025 {
            side = .left
        } else if right < left - 0.025 {
            side = .right
        } else {
            side = .center
        }
        return (coverage, side)
    }

    static func brightestSide(in grid: [Double], columns: Int, rows: Int) -> OpenSide {
        let mid = columns / 2
        var leftSum = 0.0
        var leftCount = 0.0
        var rightSum = 0.0
        var rightCount = 0.0
        for row in 0..<rows {
            let offset = row * columns
            for column in 0..<mid {
                leftSum += grid[offset + column]
                leftCount += 1
            }
            for column in mid..<columns {
                rightSum += grid[offset + column]
                rightCount += 1
            }
        }
        let left = leftSum / max(leftCount, 1)
        let right = rightSum / max(rightCount, 1)
        if left > right + 0.025 { return .left }
        if right > left + 0.025 { return .right }
        return .center
    }

    // MARK: - Leading lines (Sobel + Hough + segment trimming)

    static func edgeField(in grid: [Double], columns: Int, rows: Int) -> (magnitude: [Double], points: [(x: Double, y: Double, magnitude: Double)]) {
        var magnitude = [Double](repeating: 0, count: columns * rows)
        // Light 3x3 box blur first so sensor noise does not dominate the edges.
        var smooth = grid
        if columns > 2, rows > 2 {
            for y in 1..<(rows - 1) {
                for x in 1..<(columns - 1) {
                    let i = y * columns + x
                    let sum = grid[i] + grid[i - 1] + grid[i + 1]
                        + grid[i - columns] + grid[i + columns]
                        + grid[i - columns - 1] + grid[i - columns + 1]
                        + grid[i + columns - 1] + grid[i + columns + 1]
                    smooth[i] = sum / 9.0
                }
            }
        }

        var values: [Double] = []
        values.reserveCapacity(columns * rows)
        for y in 1..<(rows - 1) {
            for x in 1..<(columns - 1) {
                let i = y * columns + x
                let gx = -smooth[i - columns - 1] + smooth[i - columns + 1]
                    - 2 * smooth[i - 1] + 2 * smooth[i + 1]
                    - smooth[i + columns - 1] + smooth[i + columns + 1]
                let gy = -smooth[i - columns - 1] - 2 * smooth[i - columns] - smooth[i - columns + 1]
                    + smooth[i + columns - 1] + 2 * smooth[i + columns] + smooth[i + columns + 1]
                let mag = (gx * gx + gy * gy).squareRoot()
                magnitude[i] = mag
                values.append(mag)
            }
        }
        guard !values.isEmpty else { return (magnitude, []) }
        let sorted = values.sorted()
        let p80 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.80))]
        let threshold = max(0.045, p80)

        var points: [(x: Double, y: Double, magnitude: Double)] = []
        for y in 1..<(rows - 1) {
            for x in 1..<(columns - 1) {
                let value = magnitude[y * columns + x]
                if value >= threshold {
                    points.append((Double(x), Double(y), value))
                }
            }
        }
        return (magnitude, points)
    }

    private struct HoughPeak {
        let thetaIndex: Int
        let rho: Double
        let votes: Int
    }

    static func leadingLines(in grid: [Double], columns: Int, rows: Int) -> [LeadingLine] {
        let edge = edgeField(in: grid, columns: columns, rows: rows)
        let points = edge.points
        guard points.count >= 12 else { return [] }

        let diagonal = (Double(columns * columns + rows * rows)).squareRoot()
        let rhoOffset = diagonal
        let rhoBins = Int(ceil(diagonal * 2)) + 3
        var accumulator = [Int](repeating: 0, count: thetaSteps * rhoBins)
        let cosTable = (0..<thetaSteps).map { cos(Double($0) * .pi / Double(thetaSteps)) }
        let sinTable = (0..<thetaSteps).map { sin(Double($0) * .pi / Double(thetaSteps)) }

        for point in points {
            for t in 0..<thetaSteps {
                let rho = point.x * cosTable[t] + point.y * sinTable[t]
                let bin = Int((rho + rhoOffset).rounded())
                guard bin >= 0, bin < rhoBins else { continue }
                accumulator[t * rhoBins + bin] += 1
            }
        }

        let minimumVotes = max(9, Int(Double(points.count) * 0.025))
        var candidates: [HoughPeak] = []
        for t in 0..<thetaSteps {
            for b in 0..<rhoBins {
                let votes = accumulator[t * rhoBins + b]
                guard votes >= minimumVotes else { continue }
                candidates.append(HoughPeak(thetaIndex: t, rho: Double(b) - rhoOffset, votes: votes))
            }
        }
        candidates.sort { lhs, rhs in
            if lhs.votes != rhs.votes { return lhs.votes > rhs.votes }
            if lhs.thetaIndex != rhs.thetaIndex { return lhs.thetaIndex < rhs.thetaIndex }
            return lhs.rho < rhs.rho
        }

        var peaks: [HoughPeak] = []
        for candidate in candidates {
            guard peaks.count < maxPeaks else { break }
            let suppress = peaks.contains { existing in
                let dTheta = abs(existing.thetaIndex - candidate.thetaIndex)
                let wrapped = min(dTheta, thetaSteps - dTheta)
                return wrapped <= 2 && abs(existing.rho - candidate.rho) <= 3.0
            }
            if !suppress { peaks.append(candidate) }
        }

        struct CandidateLine {
            let peak: HoughPeak
            let theta: Double
            let start: CGPoint
            let end: CGPoint
            let lengthRatio: Double
            let support: Int
        }

        var found: [CandidateLine] = []
        for peak in peaks {
            let theta = Double(peak.thetaIndex) * .pi / Double(thetaSteps)
            let nx = cos(theta)
            let ny = sin(theta)
            let dx = -ny
            let dy = nx

            var tMin = Double.infinity
            var tMax = -Double.infinity
            var support = 0
            for point in points {
                let distance = abs(point.x * nx + point.y * ny - peak.rho)
                guard distance <= 1.35 else { continue }
                let t = point.x * dx + point.y * dy
                if t < tMin { tMin = t }
                if t > tMax { tMax = t }
                support += 1
            }
            guard support >= minimumVotes, tMin.isFinite, tMax.isFinite else { continue }
            let span = tMax - tMin
            let lengthRatio = span / diagonal
            guard lengthRatio >= 0.30 else { continue }

            let footX = peak.rho * nx
            let footY = peak.rho * ny
            let p0 = CGPoint(
                x: clamp(footX + dx * tMin, 0, Double(columns - 1)),
                y: clamp(footY + dy * tMin, 0, Double(rows - 1))
            )
            let p1 = CGPoint(
                x: clamp(footX + dx * tMax, 0, Double(columns - 1)),
                y: clamp(footY + dy * tMax, 0, Double(rows - 1))
            )
            // Grid -> Vision-normalized (y flips).
            let start = CGPoint(
                x: Double(p0.x) / Double(columns - 1),
                y: 1.0 - Double(p0.y) / Double(rows - 1)
            )
            let end = CGPoint(
                x: Double(p1.x) / Double(columns - 1),
                y: 1.0 - Double(p1.y) / Double(rows - 1)
            )
            found.append(
                CandidateLine(
                    peak: peak,
                    theta: theta,
                    start: start,
                    end: end,
                    lengthRatio: lengthRatio,
                    support: support
                )
            )
        }

        // Prefer strong, long, and reasonably diagonal lines. Very short/axis-aligned
        // wallpaper edges are suppressed by the 0.30 diagonal length floor already.
        found.sort { lhs, rhs in
            let left = Double(lhs.peak.votes) + lhs.lengthRatio * 18.0
            let right = Double(rhs.peak.votes) + rhs.lengthRatio * 18.0
            return left > right
        }

        // Non-maximum suppression in image space so near-duplicate lines (parallel
        // edges of the same curb, for example) do not crowd the overlay.
        var selected: [CandidateLine] = []
        for candidate in found {
            if selected.count >= maxLines { break }
            let duplicate = selected.contains { existing in
                let a = lineAngleDifference(existing.theta, candidate.theta)
                let midExisting = CGPoint(
                    x: (existing.start.x + existing.end.x) / 2,
                    y: (existing.start.y + existing.end.y) / 2
                )
                let midCandidate = CGPoint(
                    x: (candidate.start.x + candidate.end.x) / 2,
                    y: (candidate.start.y + candidate.end.y) / 2
                )
                let dx = Double(midExisting.x - midCandidate.x)
                let dy = Double(midExisting.y - midCandidate.y)
                return a < 11.0 && (dx * dx + dy * dy).squareRoot() < 0.12
            }
            if !duplicate { selected.append(candidate) }
        }

        let maxVotes = max(1, selected.map { $0.peak.votes }.max() ?? 1)
        return selected.enumerated().map { index, line in
            let voteStrength = Double(line.peak.votes) / Double(maxVotes)
            let strength = clamp(0.38 + 0.62 * voteStrength, 0.35, 1.0)
            return LeadingLine(id: index, start: line.start, end: line.end, strength: strength)
        }
    }

    private static func lineAngleDifference(_ a: Double, _ b: Double) -> Double {
        var d = abs(a - b)
        if d > .pi / 2 { d = .pi - d }
        return d * 180.0 / .pi
    }

    // MARK: - Vanishing point

    static func vanishingPoint(from lines: [LeadingLine], columns: Int, rows: Int) -> CGPoint? {
        guard lines.count >= 2 else { return nil }
        // Convert each line back to grid space (top-left, x right, y down).
        struct GridLine {
            let nx: Double
            let ny: Double
            let rho: Double
            let weight: Double
        }
        var gridLines: [GridLine] = []
        for line in lines.prefix(3) {
            let x0 = Double(line.start.x) * Double(columns - 1)
            let y0 = (1.0 - Double(line.start.y)) * Double(rows - 1)
            let x1 = Double(line.end.x) * Double(columns - 1)
            let y1 = (1.0 - Double(line.end.y)) * Double(rows - 1)
            let dx = x1 - x0
            let dy = y1 - y0
            let length = (dx * dx + dy * dy).squareRoot()
            guard length > 1e-3 else { continue }
            // Normal form: nx*x + ny*y = rho
            let nx = -dy / length
            let ny = dx / length
            let rho = nx * x0 + ny * y0
            gridLines.append(GridLine(nx: nx, ny: ny, rho: rho, weight: max(line.strength, 0.1)))
        }
        guard gridLines.count >= 2 else { return nil }

        // Require at least one pair that actually converges (not parallel).
        var hasConvergingPair = false
        for i in 0..<gridLines.count {
            for j in (i + 1)..<gridLines.count {
                let cross = abs(gridLines[i].nx * gridLines[j].ny - gridLines[i].ny * gridLines[j].nx)
                let sinAngle = min(1.0, cross)
                if sinAngle > 0.16 && sinAngle < 0.97 {
                    hasConvergingPair = true
                }
            }
        }
        guard hasConvergingPair else { return nil }

        // Weighted least squares: minimize sum w * (n.p - rho)^2.
        var a11 = 0.0, a12 = 0.0, a22 = 0.0, b1 = 0.0, b2 = 0.0
        for line in gridLines {
            a11 += line.weight * line.nx * line.nx
            a12 += line.weight * line.nx * line.ny
            a22 += line.weight * line.ny * line.ny
            b1 += line.weight * line.rho * line.nx
            b2 += line.weight * line.rho * line.ny
        }
        let det = a11 * a22 - a12 * a12
        guard abs(det) > 1e-3 else { return nil }
        let gx = (b1 * a22 - b2 * a12) / det
        let gy = (a11 * b2 - a12 * b1) / det
        let nxNorm = (gx / Double(columns - 1))
        let nyNorm = 1.0 - (gy / Double(rows - 1))
        // Only accept a vanishing point near or inside the frame.
        guard nxNorm >= -0.25, nxNorm <= 1.25, nyNorm >= -0.25, nyNorm <= 1.25 else { return nil }
        return CGPoint(
            x: clamp(nxNorm, 0, 1),
            y: clamp(nyNorm, 0, 1)
        )
    }

    // MARK: - Symmetry & natural frame

    static func symmetryScore(in grid: [Double], columns: Int, rows: Int) -> Double {
        var difference = 0.0
        var total = 0.0
        var count = 0.0
        for row in 0..<rows {
            let offset = row * columns
            for column in 0..<(columns / 2) {
                let left = grid[offset + column]
                let right = grid[offset + (columns - 1 - column)]
                difference += abs(left - right)
                total += left + right
                count += 2
            }
        }
        guard count > 0 else { return 0 }
        let normalizedDifference = difference / max(total / count * count, 1e-6)
        // Also reward low absolute difference (uniform/plain backgrounds are balanced).
        let absoluteDifference = difference / count
        let similarity = 1.0 - min(1.0, (normalizedDifference * 0.75 + absoluteDifference * 1.6))
        return clamp(similarity, 0, 1)
    }

    static func hasNaturalFrame(
        grid: [Double],
        columns: Int,
        rows: Int,
        labels: [SceneLabel]
    ) -> Bool {
        let frameWords = ["door", "doorway", "window", "arch", "archway", "gate", "tunnel", "frame", "frame"]
        for label in labels where label.confidence >= 0.08 {
            let lower = label.identifier.lowercased()
            if frameWords.contains(where: { lower.contains($0) }) {
                return true
            }
        }
        // Fallback: strong edges around all four sides relative to the interior.
        guard columns > 4, rows > 4 else { return false }
        let edge = edgeField(in: grid, columns: columns, rows: rows)
        let magnitude = edge.magnitude
        var borderSum = 0.0
        var borderCount = 0.0
        var interiorSum = 0.0
        var interiorCount = 0.0
        for y in 0..<rows {
            for x in 0..<columns {
                let value = magnitude[y * columns + x]
                let onBorder = x <= 1 || x >= columns - 2 || y <= 1 || y >= rows - 2
                if onBorder {
                    borderSum += value
                    borderCount += 1
                } else {
                    interiorSum += value
                    interiorCount += 1
                }
            }
        }
        let border = borderSum / max(borderCount, 1)
        let interior = interiorSum / max(interiorCount, 1)
        return border > 0.06 && border > interior * 1.35
    }

    // MARK: - Helpers

    private static func makeSummary(
        lines: [LeadingLine],
        vanishingPoint: CGPoint?,
        symmetry: Double,
        naturalFrame: Bool,
        openSide: OpenSide,
        brightestSide: OpenSide,
        shadowCoverage: Double,
        shadowSide: OpenSide
    ) -> String {
        var parts: [String] = []
        if lines.isEmpty {
            parts.append("No strong leading lines")
        } else {
            parts.append("\(lines.count) leading line\(lines.count == 1 ? "" : "s")")
            if let vp = vanishingPoint {
                let horizontal = vp.x < 0.38 ? "left" : (vp.x > 0.62 ? "right" : "center")
                parts.append("vanishing point \(horizontal)")
            }
        }
        if symmetry >= 0.72 { parts.append("symmetry") }
        if naturalFrame { parts.append("natural frame") }
        if openSide != .center { parts.append("open space \(openSide.displayName)") }
        if brightestSide != .center { parts.append("brightest light \(brightestSide.displayName)") }
        if shadowCoverage >= 0.08 {
            let side = shadowSide == .center ? "" : " on the \(shadowSide.displayName)"
            parts.append("shadows ~\(Int((shadowCoverage * 100).rounded()))%\(side)")
        }
        return parts.joined(separator: " · ")
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }
}
