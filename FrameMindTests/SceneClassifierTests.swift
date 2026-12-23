import CoreGraphics
import XCTest
@testable import FrameMind

final class SceneClassifierTests: XCTestCase {
    private func input(
        poses: Int = 1,
        faces: Int = 1,
        faceHeight: Double? = 0.12,
        bodyHeight: Double? = 0.5,
        ankles: Bool = false,
        knees: Bool = false,
        lighting: LightingMetrics = TestFixtures.lighting()
    ) -> SceneClassificationInput {
        SceneClassificationInput(
            poseCount: poses,
            faceCount: faces,
            primaryFaceHeightRatio: faceHeight,
            primaryBodyHeightRatio: bodyHeight,
            hasVisibleAnkles: ankles,
            hasVisibleKnees: knees,
            lighting: lighting
        )
    }

    func testCloseupWhenFaceFillsFrame() {
        let result = SceneClassifier.classify(input(faceHeight: 0.26, bodyHeight: 0.4))
        XCTAssertEqual(result, .portraitCloseup)
    }

    func testHalfBodyByDefault() {
        let result = SceneClassifier.classify(input(faceHeight: 0.12, bodyHeight: 0.5))
        XCTAssertEqual(result, .portraitHalf)
    }

    func testFullBodyFromTallBodyBox() {
        let result = SceneClassifier.classify(input(faceHeight: 0.10, bodyHeight: 0.8, ankles: false))
        XCTAssertEqual(result, .portraitFull)
    }

    func testFullBodyFromVisibleAnkles() {
        let result = SceneClassifier.classify(input(faceHeight: 0.16, bodyHeight: 0.5, ankles: true))
        XCTAssertEqual(result, .portraitFull)
    }

    func testGroupShotForMultiplePeople() {
        let result = SceneClassifier.classify(input(poses: 2, faces: 2, faceHeight: 0.1, bodyHeight: 0.45))
        XCTAssertEqual(result, .groupShot)
    }

    func testHeadToBodyRatioCanIndicateCloseupAndFullBody() {
        let closeup = SceneClassificationInput(
            poseCount: 1,
            faceCount: 1,
            primaryFaceHeightRatio: 0.14,
            primaryBodyHeightRatio: 0.45,
            hasVisibleAnkles: false,
            hasVisibleKnees: false,
            lighting: TestFixtures.lighting(),
            headToBodyRatio: 0.33
        )
        XCTAssertEqual(SceneClassifier.classify(closeup), .portraitCloseup)

        let full = SceneClassificationInput(
            poseCount: 1,
            faceCount: 1,
            primaryFaceHeightRatio: 0.08,
            primaryBodyHeightRatio: 0.60,
            hasVisibleAnkles: false,
            hasVisibleKnees: false,
            lighting: TestFixtures.lighting(),
            headToBodyRatio: 0.105
        )
        XCTAssertEqual(SceneClassifier.classify(full), .portraitFull)
    }

    func testBacklitBeatsPortraitFraming() {
        let backlit = TestFixtures.lighting(
            condition: .backlit,
            mean: 0.45,
            subject: 0.25,
            background: 0.7,
            isBacklit: true,
            suggestedBias: 0.8
        )
        let result = SceneClassifier.classify(input(poses: 2, faces: 2, faceHeight: 0.2, bodyHeight: 0.7, lighting: backlit))
        XCTAssertEqual(result, .backlit)
    }

    func testLowLightSceneWithoutPeople() {
        let low = TestFixtures.lighting(condition: .lowLight, mean: 0.16, subject: nil, isLowLight: true, suggestedBias: 0.9)
        let result = SceneClassifier.classify(input(poses: 0, faces: 0, faceHeight: nil, bodyHeight: nil, lighting: low))
        XCTAssertEqual(result, .lowLight)
    }

    func testLowLightBeatsGroup() {
        let low = TestFixtures.lighting(condition: .lowLight, mean: 0.16, subject: 0.15, isLowLight: true, suggestedBias: 0.9)
        let result = SceneClassifier.classify(input(poses: 3, faces: 3, lighting: low))
        XCTAssertEqual(result, .lowLight)
    }

    func testGeneralWithoutPeople() {
        let result = SceneClassifier.classify(input(poses: 0, faces: 0, faceHeight: nil, bodyHeight: nil))
        XCTAssertEqual(result, .general)
    }

    func testCompositionScorePerfectForCenteredTargetSizedBox() {
        // Center (0.5, 0.5), target height 0.5, top at 0.25 -> ideal on every term.
        let box = VisionRect(x: 0.35, y: 0.25, width: 0.3, height: 0.5)
        let score = SceneClassifier.compositionScore(box: box, targetHeight: 0.5)
        XCTAssertEqual(score, 1.0, accuracy: 0.0001)
    }

    func testCompositionScoreLowerForEdgeBox() {
        let centered = VisionRect(x: 0.35, y: 0.25, width: 0.3, height: 0.5)
        let edge = VisionRect(x: 0.02, y: 0.02, width: 0.3, height: 0.2)

        let centeredScore = SceneClassifier.compositionScore(box: centered, targetHeight: 0.5)
        let edgeScore = SceneClassifier.compositionScore(box: edge, targetHeight: 0.5)

        XCTAssertLessThan(edgeScore, centeredScore)
        XCTAssertGreaterThanOrEqual(edgeScore, 0)
        XCTAssertLessThanOrEqual(centeredScore, 1)
    }

    func testCompositionScoreWithoutSubjectIsNeutral() {
        XCTAssertEqual(SceneClassifier.compositionScore(box: nil, targetHeight: 0.5), 0.55, accuracy: 0.0001)
    }
}
