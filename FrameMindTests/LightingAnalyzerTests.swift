import CoreVideo
import Foundation
import XCTest
@testable import FrameMind

final class LightingAnalyzerTests: XCTestCase {
    private let columns = 24
    private let rows = 32

    func testLowLightGridIsFlaggedAndSuggestsPositiveBias() {
        let grid = [Double](repeating: 0.15, count: columns * rows)
        let metrics = LightingAnalyzer.metrics(from: grid, columns: columns, rows: rows, subjectBoxes: [])

        XCTAssertEqual(metrics.condition, .lowLight)
        XCTAssertTrue(metrics.isLowLight)
        XCTAssertFalse(metrics.isBacklit)
        XCTAssertEqual(metrics.meanLuma, 0.15, accuracy: 0.0001)
        XCTAssertNil(metrics.subjectLuma)
        XCTAssertGreaterThanOrEqual(metrics.suggestedExposureBias, 0.5)
        XCTAssertEqual(metrics.histogram.count, 24)
        XCTAssertEqual(metrics.histogram.max() ?? 0, 1.0, accuracy: 0.0001)
    }

    func testDarkSubjectOnBrightBackgroundIsBacklit() {
        var grid = [Double](repeating: 0.72, count: columns * rows)
        for row in 10..<22 {
            for column in 8..<16 {
                grid[row * columns + column] = 0.28
            }
        }

        // The filled block in Vision space (bottom-left origin).
        let subjectBox = VisionRect(
            x: 8.0 / Double(columns),
            y: 1.0 - 22.0 / Double(rows),
            width: 8.0 / Double(columns),
            height: 12.0 / Double(rows)
        )
        let metrics = LightingAnalyzer.metrics(
            from: grid,
            columns: columns,
            rows: rows,
            subjectBoxes: [subjectBox]
        )

        XCTAssertTrue(metrics.isBacklit)
        XCTAssertFalse(metrics.isLowLight)
        XCTAssertEqual(metrics.condition, .backlit)
        XCTAssertEqual(metrics.subjectLuma ?? 0, 0.28, accuracy: 0.0001)
        XCTAssertEqual(metrics.backgroundLuma, 0.72, accuracy: 0.0001)
        XCTAssertGreaterThan(metrics.suggestedExposureBias, 0.3)
        XCTAssertGreaterThan(metrics.subjectContrast, 0.3)
    }

    func testUniformMidtoneGridIsBalanced() {
        let grid = [Double](repeating: 0.5, count: columns * rows)
        let metrics = LightingAnalyzer.metrics(from: grid, columns: columns, rows: rows, subjectBoxes: [])

        XCTAssertEqual(metrics.condition, .balanced)
        XCTAssertFalse(metrics.isBacklit)
        XCTAssertFalse(metrics.isLowLight)
        XCTAssertFalse(metrics.isOverexposed)
        XCTAssertEqual(metrics.meanLuma, 0.5, accuracy: 0.0001)
        XCTAssertEqual(metrics.suggestedExposureBias, 0, accuracy: 0.0001)
    }

    func testClippedHighlightsAreOverexposed() {
        let grid = [Double](repeating: 0.98, count: columns * rows)
        let metrics = LightingAnalyzer.metrics(from: grid, columns: columns, rows: rows, subjectBoxes: [])

        XCTAssertEqual(metrics.condition, .overexposed)
        XCTAssertTrue(metrics.isOverexposed)
        XCTAssertEqual(metrics.highlightClip, 1.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.suggestedExposureBias, -0.5, accuracy: 0.0001)
    }

    func testInvalidGridReturnsNeutralMetrics() {
        let metrics = LightingAnalyzer.metrics(from: [0.5, 0.5], columns: 24, rows: 32, subjectBoxes: [])
        XCTAssertEqual(metrics, .neutral)
    }

    func testFullRangePixelBufferSamplingReadsLumaPlane() throws {
        var optionalBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            64,
            96,
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            nil,
            &optionalBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(optionalBuffer)

        XCTAssertEqual(CVPixelBufferLockBaseAddress(pixelBuffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0))
        let pointer = base.assumingMemoryBound(to: UInt8.self)

        for row in 0..<height {
            let rowPointer = pointer.advanced(by: row * bytesPerRow)
            for column in 0..<width {
                rowPointer[column] = 128
            }
        }

        let metrics = LightingAnalyzer().analyze(pixelBuffer: pixelBuffer, subjectBoxes: [])
        XCTAssertEqual(metrics.meanLuma, 128.0 / 255.0, accuracy: 0.02)
        XCTAssertEqual(metrics.condition, .balanced)
        XCTAssertEqual(metrics.histogram.count, 24)
    }
}
