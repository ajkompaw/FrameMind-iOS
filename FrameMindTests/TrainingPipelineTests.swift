import CoreGraphics
import Foundation
import XCTest
@testable import FrameMind

final class TrainingPipelineTests: XCTestCase {
    private func golden() throws -> (document: [String: Any], vector: [Float], score: Float) {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Training/artifacts/golden_features.json")
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let vector = try XCTUnwrap(object["feature_vector"] as? [NSNumber]).map(\.floatValue)
        let score = try XCTUnwrap(object["expected_score"] as? NSNumber).floatValue
        return (object, vector, score)
    }

    func testSwiftFeatureBuilderMatchesPythonGoldenVector() throws {
        let golden = try golden()
        let pose = try XCTUnwrap(PhotographerKnowledgeBase.bundled.pose(id: "triangle"))
        let context = PoseFeatureBuilder.contextVector(
            environment: .urban,
            peopleCount: 1,
            coverage: 0.55,
            centerX: 0.55,
            width: 900,
            height: 1200
        )
        let poseVector = PoseFeatureBuilder.poseVector(for: pose)
        let features = context + poseVector

        XCTAssertEqual(context.count, PoseFeatureBuilder.contextDimension)
        XCTAssertEqual(poseVector.count, PoseFeatureBuilder.poseDimension)
        XCTAssertEqual(features.count, PoseFeatureBuilder.featureDimension)
        XCTAssertEqual(features.count, golden.vector.count)

        for (index, pair) in zip(features, golden.vector).enumerated() {
            XCTAssertEqual(pair.0, pair.1, accuracy: 0.00002, "Feature \(index) drifted from Training/features.py")
        }
    }

    func testBundledCoreMLModelMatchesPyTorchGoldenScore() throws {
        let golden = try golden()
        let model = PoseContextModel(bundle: .main)
        XCTAssertTrue(model.isAvailable, "PoseContextRanker.mlmodel(c) is not in the app bundle")
        let score = try XCTUnwrap(model.score(features: golden.vector))
        XCTAssertEqual(score, golden.score, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(score, 0)
        XCTAssertLessThanOrEqual(score, 1)
    }

    func testFeatureBuilderContextBucketsMatchTrainingSpec() {
        let close = PoseFeatureBuilder.contextVector(
            environment: .beach,
            peopleCount: 4,
            coverage: 0.80,
            centerX: 0.30,
            width: 900,
            height: 1200
        )
        XCTAssertEqual(close[2], 1, "beach one-hot")
        XCTAssertEqual(close[11], 1, "group people bucket")
        XCTAssertEqual(close[12], 1, "close coverage bucket")
        XCTAssertEqual(close[16], 1, "subject on left -> open space right")
        XCTAssertEqual(close[18], 1, "portrait orientation")
        XCTAssertEqual(close[21], 0.80, accuracy: 0.0001)
        XCTAssertEqual(close[22], 4.0 / 6.0, accuracy: 0.0001)
        XCTAssertEqual(close[23], 0.40, accuracy: 0.0001)

        let wide = PoseFeatureBuilder.contextVector(
            environment: .urban,
            peopleCount: 2,
            coverage: 0.25,
            centerX: 0.68,
            width: 1600,
            height: 900
        )
        XCTAssertEqual(wide[1], 1, "urban one-hot")
        XCTAssertEqual(wide[10], 1, "duo bucket")
        XCTAssertEqual(wide[14], 1, "wide framing bucket")
        XCTAssertEqual(wide[15], 1, "subject on right -> open space left")
        XCTAssertEqual(wide[20], 1, "landscape orientation")
    }

    func testPoseLibraryCoversDynamicOutfitsAndAngles() {
        let poses = PhotographerKnowledgeBase.bundled.poses
        XCTAssertGreaterThanOrEqual(poses.count, 25)
        let angles = Set(poses.map(\.poseAngleClass))
        XCTAssertTrue(angles.contains(.lowAngle))
        XCTAssertTrue(angles.contains(.overhead))
        XCTAssertTrue(angles.contains(.wideAngle))
        let outfits = Set(poses.flatMap { $0.outfits ?? [] })
        for expected in ["formal", "casual", "street", "cosplay", "athletic", "outerwear"] {
            XCTAssertTrue(outfits.contains(expected), "Missing \(expected) poses")
        }
        for filter in PoseLibraryFilter.allCases {
            XCTAssertFalse(poses.filter { filter.matches($0) }.isEmpty, "Empty filter \(filter.title)")
        }
    }
}
