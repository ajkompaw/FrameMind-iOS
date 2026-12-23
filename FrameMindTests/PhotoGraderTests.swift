import UIKit
import XCTest
@testable import FrameMind

final class PhotoGraderTests: XCTestCase {
    @MainActor
    func testLookRecipeProducesDecodableImageWithSameDimensions() async throws {
        let size = CGSize(width: 64, height: 48)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.55, green: 0.42, blue: 0.32, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let inputData = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))

        let recipe = FilterRecipe(
            exposureEV: 0.1,
            brightness: 0.02,
            contrast: 1.1,
            saturation: 0.9,
            vibrance: 0.1,
            warmth: 0.2,
            tint: 0.0,
            bloom: 0.2,
            grain: 0.3,
            vignette: 0.2,
            fade: 0.1
        )

        let outputData = try XCTUnwrap(PhotoGrader.apply(recipe: recipe, to: inputData, format: .jpeg))
        let outputImage = try XCTUnwrap(UIImage(data: outputData))

        XCTAssertEqual(Int((outputImage.size.width * outputImage.scale).rounded()), 64)
        XCTAssertEqual(Int((outputImage.size.height * outputImage.scale).rounded()), 48)
        XCTAssertNotEqual(outputData, inputData)
    }

    @MainActor
    func testProRAWIsNeverGraded() {
        let recipe = PhotographerKnowledgeBase.bundled.look(id: "look_golden_hour")?.recipe ?? .neutral
        XCTAssertNil(PhotoGrader.apply(recipe: recipe, to: Data([0x01, 0x02]), format: .proRAW))
    }

    @MainActor
    func testInvalidImageDataReturnsNil() {
        let recipe = PhotographerKnowledgeBase.bundled.look(id: "look_soft_minimal")?.recipe ?? .neutral
        XCTAssertNil(PhotoGrader.apply(recipe: recipe, to: Data("not an image".utf8), format: .jpeg))
    }
}
