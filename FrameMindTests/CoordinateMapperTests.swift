import CoreGraphics
import XCTest
@testable import FrameMind

final class CoordinateMapperTests: XCTestCase {
    func testVisionRectFlipsYForBackCamera() {
        let box = VisionRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        let rect = CoordinateMapper.viewRect(
            fromVisionRect: box,
            imageSize: CGSize(width: 1000, height: 1000),
            viewSize: CGSize(width: 500, height: 500),
            mirrored: false
        )

        // Vision y=0.2...0.6 (from bottom) becomes top-left y=0.4...0.8.
        XCTAssertEqual(rect.minX, 50, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 200, accuracy: 0.001)
        XCTAssertEqual(rect.width, 150, accuracy: 0.001)
        XCTAssertEqual(rect.height, 200, accuracy: 0.001)
    }

    func testVisionRectMirrorsXForFrontCamera() {
        let box = VisionRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        let rect = CoordinateMapper.viewRect(
            fromVisionRect: box,
            imageSize: CGSize(width: 1000, height: 1000),
            viewSize: CGSize(width: 500, height: 500),
            mirrored: true
        )

        // Mirrored left = 1 - 0.4 = 0.6, width stays 0.3.
        XCTAssertEqual(rect.minX, 300, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 200, accuracy: 0.001)
        XCTAssertEqual(rect.width, 150, accuracy: 0.001)
        XCTAssertEqual(rect.height, 200, accuracy: 0.001)
    }

    func testPreviewNormalizedPointFlipsAndMirrors() {
        let back = CoordinateMapper.previewNormalizedPoint(
            fromVisionPoint: CGPoint(x: 0.2, y: 0.25),
            mirrored: false
        )
        XCTAssertEqual(back.x, 0.2, accuracy: 0.0001)
        XCTAssertEqual(back.y, 0.75, accuracy: 0.0001)

        let front = CoordinateMapper.previewNormalizedPoint(
            fromVisionPoint: CGPoint(x: 0.2, y: 0.25),
            mirrored: true
        )
        XCTAssertEqual(front.x, 0.8, accuracy: 0.0001)
        XCTAssertEqual(front.y, 0.75, accuracy: 0.0001)
    }

    func testAspectFillCropsImageHorizontallyOnNarrowView() {
        // 1000x1000 image in a 400x800 view: scale 0.8, displayed 800x800, x offset -200.
        let imageSize = CGSize(width: 1000, height: 1000)
        let viewSize = CGSize(width: 400, height: 800)

        let center = CoordinateMapper.viewPoint(
            fromVisionPoint: CGPoint(x: 0.5, y: 0.5),
            imageSize: imageSize,
            viewSize: viewSize,
            mirrored: false
        )
        XCTAssertEqual(center.x, 200, accuracy: 0.001)
        XCTAssertEqual(center.y, 400, accuracy: 0.001)

        let box = VisionRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
        let rect = CoordinateMapper.viewRect(
            fromVisionRect: box,
            imageSize: imageSize,
            viewSize: viewSize,
            mirrored: false
        )
        XCTAssertEqual(rect.minX, 120, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 320, accuracy: 0.001)
        XCTAssertEqual(rect.midX, 200, accuracy: 0.001)
        XCTAssertEqual(rect.midY, 400, accuracy: 0.001)
        XCTAssertEqual(rect.width, 160, accuracy: 0.001)
        XCTAssertEqual(rect.height, 160, accuracy: 0.001)
    }

    func testAspectFillCentersPortraitImageOnTallPhoneView() {
        let imageSize = CGSize(width: 900, height: 1200)
        let viewSize = CGSize(width: 390, height: 844)
        let layout = CoordinateMapper.aspectFillLayout(imageSize: imageSize, viewSize: viewSize)

        XCTAssertEqual(layout.scale, 844.0 / 1200.0, accuracy: 0.0001)
        XCTAssertEqual(layout.offsetY, 0, accuracy: 0.001)
        XCTAssertLessThan(layout.offsetX, 0) // sides are cropped

        let centeredBox = VisionRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)
        let rect = CoordinateMapper.viewRect(
            fromVisionRect: centeredBox,
            imageSize: imageSize,
            viewSize: viewSize,
            mirrored: false
        )
        XCTAssertEqual(rect.midX, 195, accuracy: 0.001)
        XCTAssertEqual(rect.midY, 422, accuracy: 0.001)
    }

    func testLayerPointForFocusPointMapsCenterToCenter() {
        let imageSize = CGSize(width: 900, height: 1200)
        let layerSize = CGSize(width: 390, height: 844)
        let point = CoordinateMapper.layerPoint(
            fromNormalizedPreviewPoint: CGPoint(x: 0.5, y: 0.5),
            imageSize: imageSize,
            layerSize: layerSize
        )
        XCTAssertEqual(point.x, 195, accuracy: 0.001)
        XCTAssertEqual(point.y, 422, accuracy: 0.001)
    }

    func testIntersectionOverUnion() {
        let a = VisionRect(x: 0, y: 0, width: 0.5, height: 0.5)
        let b = VisionRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        XCTAssertEqual(a.intersectionOverUnion(with: b), 0.0625 / (0.25 + 0.25 - 0.0625), accuracy: 0.0001)

        let c = VisionRect(x: 0.8, y: 0.8, width: 0.1, height: 0.1)
        XCTAssertEqual(a.intersectionOverUnion(with: c), 0, accuracy: 0.0001)
    }
}
