import CoreGraphics
import CoreVideo
import Foundation

/// Fast luma + histogram analyzer. It samples a strided grid directly from the
/// pixel buffer's Y plane (falling back to packed BGRA), which is far cheaper than
/// converting every frame to an image.
struct LightingAnalyzer: Sendable {
    static let gridColumns = 48
    static let gridRows = 64
    static let histogramBinCount = 24

    func analyze(pixelBuffer: CVPixelBuffer, subjectBoxes: [VisionRect]) -> LightingMetrics {
        let grid = Self.sampleLumaGrid(
            pixelBuffer: pixelBuffer,
            columns: Self.gridColumns,
            rows: Self.gridRows
        )
        return Self.metrics(
            from: grid,
            columns: Self.gridColumns,
            rows: Self.gridRows,
            subjectBoxes: subjectBoxes
        )
    }

    // MARK: - Pixel buffer sampling

    static func sampleLumaGrid(pixelBuffer: CVPixelBuffer, columns: Int, rows: Int) -> [Double] {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width > 0, height > 0, columns > 0, rows > 0 else { return [] }

        let lockStatus = CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        guard lockStatus == kCVReturnSuccess else { return [] }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        var values = [Double](repeating: 0, count: columns * rows)
        let planeCount = CVPixelBufferGetPlaneCount(pixelBuffer)

        if planeCount > 0, let yBase = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) {
            // Planar YCbCr (420f in this app): read only the luma plane.
            let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
            let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
            let isVideoRange = format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            let yPlane = yBase.assumingMemoryBound(to: UInt8.self)

            for row in 0..<rows {
                let sourceY = min(height - 1, Int((Double(row) + 0.5) * Double(height) / Double(rows)))
                let rowPointer = yPlane.advanced(by: sourceY * bytesPerRow)
                let rowOffset = row * columns
                for column in 0..<columns {
                    let sourceX = min(width - 1, Int((Double(column) + 0.5) * Double(width) / Double(columns)))
                    let raw = Double(rowPointer[sourceX])
                    let normalized = isVideoRange ? (raw - 16.0) / 219.0 : raw / 255.0
                    values[rowOffset + column] = min(max(normalized, 0), 1)
                }
            }
        } else if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
            // Packed fallback (BGRA). The video output is configured for 420f, but this
            // keeps the analyzer robust if a different format is supplied.
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
            let bytes = base.assumingMemoryBound(to: UInt8.self)
            let isBGRA = format == kCVPixelFormatType_32BGRA

            for row in 0..<rows {
                let sourceY = min(height - 1, Int((Double(row) + 0.5) * Double(height) / Double(rows)))
                let rowPointer = bytes.advanced(by: sourceY * bytesPerRow)
                let rowOffset = row * columns
                for column in 0..<columns {
                    let sourceX = min(width - 1, Int((Double(column) + 0.5) * Double(width) / Double(columns)))
                    let pixel = rowPointer.advanced(by: sourceX * 4)
                    let r = Double(isBGRA ? pixel[2] : pixel[0])
                    let g = Double(pixel[1])
                    let b = Double(isBGRA ? pixel[0] : pixel[2])
                    let luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
                    values[rowOffset + column] = min(max(luma, 0), 1)
                }
            }
        }

        return values
    }

    // MARK: - Metrics

    /// Pure analysis of a luma grid. `grid` is row-major with row 0 at the top of the
    /// frame. `subjectBoxes` use Vision coordinates (bottom-left origin).
    static func metrics(
        from grid: [Double],
        columns: Int,
        rows: Int,
        subjectBoxes: [VisionRect]
    ) -> LightingMetrics {
        guard columns > 0, rows > 0, grid.count == columns * rows else { return .neutral }

        let count = Double(grid.count)
        let mean = grid.reduce(0, +) / count
        let highlightClip = Double(grid.filter { $0 >= 0.94 }.count) / count
        let shadowCrush = Double(grid.filter { $0 <= 0.06 }.count) / count

        var bins = [Double](repeating: 0, count: histogramBinCount)
        for value in grid {
            let index = min(histogramBinCount - 1, max(0, Int(value * Double(histogramBinCount))))
            bins[index] += 1
        }
        let peak = max(bins.max() ?? 1, 1)
        bins = bins.map { $0 / peak }

        let boxes = subjectBoxes
            .map { $0.clamped() }
            .filter { $0.width > 0.01 && $0.height > 0.01 }

        var subjectSum = 0.0
        var subjectSamples = 0.0
        var backgroundSum = 0.0
        var backgroundSamples = 0.0

        if !boxes.isEmpty {
            for row in 0..<rows {
                let normalizedTopY = (Double(row) + 0.5) / Double(rows)
                let visionY = 1.0 - normalizedTopY
                let rowOffset = row * columns
                for column in 0..<columns {
                    let normalizedX = (Double(column) + 0.5) / Double(columns)
                    let value = grid[rowOffset + column]
                    let insideSubject = boxes.contains { box in
                        normalizedX >= Double(box.minX) && normalizedX <= Double(box.maxX)
                            && visionY >= Double(box.minY) && visionY <= Double(box.maxY)
                    }
                    if insideSubject {
                        subjectSum += value
                        subjectSamples += 1
                    } else {
                        backgroundSum += value
                        backgroundSamples += 1
                    }
                }
            }
        }

        let subjectLuma: Double? = subjectSamples > 0 ? subjectSum / subjectSamples : nil
        let backgroundLuma = backgroundSamples > 0 ? backgroundSum / backgroundSamples : mean
        let subjectValue = subjectLuma ?? mean

        let isBacklit = subjectLuma != nil
            && subjectValue + 0.16 < backgroundLuma
            && backgroundLuma > 0.38
            && subjectValue < 0.50

        let isLowLight = mean < 0.22 || (mean < 0.27 && highlightClip < 0.012)
        let isOverexposed = highlightClip > 0.16 || mean > 0.86
        let isUnderexposed = !isLowLight && mean < 0.33
        let isHarsh = !isBacklit && !isLowLight && shadowCrush > 0.18 && highlightClip > 0.025

        let condition: LightingCondition
        if isOverexposed {
            condition = .overexposed
        } else if isBacklit {
            condition = .backlit
        } else if isLowLight {
            condition = .lowLight
        } else if isHarsh {
            condition = .harsh
        } else if isUnderexposed {
            condition = .underexposed
        } else {
            condition = .balanced
        }

        let suggestedBias: Double
        switch condition {
        case .backlit:
            let contrast = backgroundLuma - subjectValue
            suggestedBias = min(max(0.35 + contrast * 1.1, 0.3), 1.0)
        case .lowLight:
            suggestedBias = mean < 0.12 ? 0.9 : 0.55
        case .overexposed:
            suggestedBias = -0.5
        case .underexposed:
            suggestedBias = 0.35
        case .harsh:
            suggestedBias = 0.1
        case .balanced:
            suggestedBias = 0
        }

        return LightingMetrics(
            meanLuma: mean,
            subjectLuma: subjectLuma,
            backgroundLuma: backgroundLuma,
            highlightClip: highlightClip,
            shadowCrush: shadowCrush,
            histogram: bins,
            condition: condition,
            isBacklit: isBacklit,
            isLowLight: isLowLight,
            suggestedExposureBias: suggestedBias
        )
    }
}
