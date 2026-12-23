import CoreGraphics
import XCTest
@testable import FrameMind

final class CoachEngineTests: XCTestCase {
    private let balanced = TestFixtures.lighting()

    private func input(
        snapshot: SceneSnapshot,
        motion: MotionSnapshot = TestFixtures.motion(),
        shutter: TimeInterval = 1.0 / 125.0,
        t: TimeInterval
    ) -> CoachInput {
        CoachInput(snapshot: snapshot, motion: motion, shutterDuration: shutter, timestamp: t)
    }

    private func backlitSnapshot() -> SceneSnapshot {
        let lighting = TestFixtures.lighting(
            condition: .backlit,
            mean: 0.45,
            subject: 0.25,
            background: 0.72,
            isBacklit: true,
            suggestedBias: 0.8
        )
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.45, width: 0.2, height: 0.18))
        return TestFixtures.snapshot(intent: .backlit, faces: [face], lighting: lighting)
    }

    private func lowLightSnapshot() -> SceneSnapshot {
        let lighting = TestFixtures.lighting(
            condition: .lowLight,
            mean: 0.16,
            subject: 0.15,
            isLowLight: true,
            suggestedBias: 0.55
        )
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.45, width: 0.2, height: 0.18))
        return TestFixtures.snapshot(intent: .lowLight, faces: [face], lighting: lighting)
    }

    // MARK: - Candidate rules

    func testBacklitTipHasPriority() {
        let result = CoachEngine.candidateTip(
            for: input(snapshot: backlitSnapshot(), motion: TestFixtures.motion(roll: 8), t: 0)
        )
        XCTAssertEqual(result?.id, "light.backlit")
        XCTAssertEqual(result?.category, .lighting)
        XCTAssertTrue(result?.text.contains("45°") ?? false)
    }

    func testSlowShutterTipBeforeGenericLowLightTip() {
        let result = CoachEngine.candidateTip(
            for: input(snapshot: lowLightSnapshot(), shutter: 1.0 / 15.0, t: 0)
        )
        XCTAssertEqual(result?.id, "light.shutter")
        XCTAssertTrue(result?.text.contains("Slow shutter 1/15s") ?? false)
    }

    func testLowLightTipSuggestsFindingBrighterLight() {
        let result = CoachEngine.candidateTip(
            for: input(snapshot: lowLightSnapshot(), shutter: 1.0 / 60.0, t: 0)
        )
        XCTAssertEqual(result?.id, "light.low")
        XCTAssertTrue(result?.text.contains("window or lamp") ?? false)
    }

    func testHorizonTipDirectionFollowsRoll() {
        let general = TestFixtures.snapshot(intent: .general)
        let left = CoachEngine.candidateTip(
            for: input(snapshot: general, motion: TestFixtures.motion(roll: 5), t: 0)
        )
        XCTAssertEqual(left?.id, "angle.horizon.left")
        XCTAssertTrue(left?.text.contains("left") ?? false)

        let right = CoachEngine.candidateTip(
            for: input(snapshot: general, motion: TestFixtures.motion(roll: -5), t: 0)
        )
        XCTAssertEqual(right?.id, "angle.horizon.right")
        XCTAssertTrue(right?.text.contains("right") ?? false)

        let level = CoachEngine.candidateTip(
            for: input(snapshot: general, motion: TestFixtures.motion(roll: 1.5), t: 0)
        )
        XCTAssertNil(level)
    }

    func testHighAndLowCameraTiltTips() {
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.45, width: 0.2, height: 0.18))
        let snapshot = TestFixtures.snapshot(intent: .portraitHalf, faces: [face], lighting: balanced)

        let high = CoachEngine.candidateTip(
            for: input(snapshot: snapshot, motion: TestFixtures.motion(tilt: 28), t: 0)
        )
        XCTAssertEqual(high?.id, "angle.lower")
        XCTAssertEqual(high?.text, "Lower the phone slightly for a more flattering angle.")

        let low = CoachEngine.candidateTip(
            for: input(snapshot: snapshot, motion: TestFixtures.motion(tilt: -25), t: 0)
        )
        XCTAssertEqual(low?.id, "angle.raise")
    }

    func testFullBodyWithoutVisibleAnklesAsksToStepBack() {
        let pose = TestFixtures.pose(
            box: VisionRect(x: 0.25, y: 0.05, width: 0.45, height: 0.9),
            joints: [
                .leftShoulder: TestFixtures.joint(0.35, 0.7),
                .rightShoulder: TestFixtures.joint(0.65, 0.7),
                .leftKnee: TestFixtures.joint(0.4, 0.25),
                .rightKnee: TestFixtures.joint(0.6, 0.25)
            ]
        )
        let snapshot = TestFixtures.snapshot(intent: .portraitFull, poses: [pose], lighting: balanced)

        let result = CoachEngine.candidateTip(for: input(snapshot: snapshot, t: 0))
        XCTAssertEqual(result?.id, "framing.fullbody.stepback")
        XCTAssertEqual(result?.text, "Step back slightly for a full-body shot.")
    }

    func testCenteredSubjectGetsRuleOfThirdsTip() {
        let pose = TestFixtures.pose(box: VisionRect(x: 0.39, y: 0.2, width: 0.22, height: 0.58))
        let snapshot = TestFixtures.snapshot(intent: .portraitHalf, poses: [pose], lighting: balanced)

        let result = CoachEngine.candidateTip(for: input(snapshot: snapshot, t: 0))
        XCTAssertEqual(result?.id, "framing.thirds.right")
        XCTAssertTrue(result?.text.contains("right grid line") ?? false)
    }

    func testPoseTipForSquareShouldersAndFrontalFace() {
        let face = TestFixtures.face(
            box: VisionRect(x: 0.62, y: 0.65, width: 0.14, height: 0.14),
            yaw: 0,
            roll: 0
        )
        let pose = TestFixtures.pose(
            box: VisionRect(x: 0.57, y: 0.2, width: 0.22, height: 0.58),
            joints: [
                .leftShoulder: TestFixtures.joint(0.70, 0.70),
                .rightShoulder: TestFixtures.joint(0.60, 0.70)
            ]
        )
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            poses: [pose],
            lighting: balanced
        )

        let result = CoachEngine.candidateTip(for: input(snapshot: snapshot, t: 0))
        XCTAssertEqual(result?.id, "pose.shoulders")
        XCTAssertEqual(result?.text, "Have them angle shoulders slightly away and chin gently down.")
    }

    func testPoseTipForWeightShiftWhenShouldersAlreadyAngled() {
        let face = TestFixtures.face(
            box: VisionRect(x: 0.62, y: 0.65, width: 0.14, height: 0.14),
            yaw: 0,
            roll: 0
        )
        let pose = TestFixtures.pose(
            box: VisionRect(x: 0.57, y: 0.2, width: 0.22, height: 0.58),
            joints: [
                .leftShoulder: TestFixtures.joint(0.70, 0.72),
                .rightShoulder: TestFixtures.joint(0.60, 0.68),
                .leftHip: TestFixtures.joint(0.66, 0.45),
                .rightHip: TestFixtures.joint(0.64, 0.45)
            ]
        )
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            poses: [pose],
            lighting: balanced
        )

        let result = CoachEngine.candidateTip(for: input(snapshot: snapshot, t: 0))
        XCTAssertEqual(result?.id, "pose.weight")
        XCTAssertTrue(result?.text.contains("Shift their weight") ?? false)
    }

    func testPosePlanCueIsUsedWhenPoseCategoryWins() {
        let face = TestFixtures.face(
            box: VisionRect(x: 0.62, y: 0.65, width: 0.14, height: 0.14),
            yaw: 0,
            roll: 0
        )
        let pose = TestFixtures.pose(
            box: VisionRect(x: 0.57, y: 0.2, width: 0.22, height: 0.58),
            joints: [
                .leftShoulder: TestFixtures.joint(0.70, 0.70),
                .rightShoulder: TestFixtures.joint(0.60, 0.70)
            ]
        )
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            poses: [pose],
            lighting: balanced
        )
        let plan = PosePreset(
            id: "triangle",
            name: "The Triangle",
            vibe: "",
            symbol: "figure.arms.open",
            bestFor: [],
            styles: [],
            instruction: "",
            coachingCue: "Weight on the back foot, one hand on the hip - make a triangle.",
            cameraHint: nil,
            avoid: "",
            keypoints: [:],
            sourceIDs: []
        )
        let coachInput = CoachInput(
            snapshot: snapshot,
            motion: TestFixtures.motion(),
            shutterDuration: 1.0 / 125.0,
            timestamp: 0,
            posePlan: plan
        )

        let result = CoachEngine.candidateTip(for: coachInput)
        XCTAssertEqual(result?.id, "pose.plan.triangle")
        XCTAssertEqual(result?.text, plan.coachingCue)
        XCTAssertEqual(result?.category, .pose)
    }

    // MARK: - Stability / hysteresis

    func testTipNeedsStabilityBeforeFirstAppearance() {
        var engine = CoachEngine()
        let backlit = backlitSnapshot()

        XCTAssertNil(engine.evaluate(input(snapshot: backlit, t: 0.0)))
        XCTAssertNil(engine.evaluate(input(snapshot: backlit, t: 0.2)))
        XCTAssertEqual(engine.evaluate(input(snapshot: backlit, t: 0.5))?.id, "light.backlit")
    }

    func testShortSpikeDoesNotReplaceCurrentTip() {
        var engine = CoachEngine()
        let backlit = backlitSnapshot()
        let low = lowLightSnapshot()

        XCTAssertNil(engine.evaluate(input(snapshot: backlit, t: 0.0)))
        XCTAssertEqual(engine.evaluate(input(snapshot: backlit, t: 0.5))?.id, "light.backlit")

        // Low light appears for only 0.7s — shorter than switchingStability (1.0s).
        XCTAssertEqual(engine.evaluate(input(snapshot: low, t: 0.6))?.id, "light.backlit")
        XCTAssertEqual(engine.evaluate(input(snapshot: low, t: 1.2))?.id, "light.backlit")

        // Backlight returns; the pending low-light tip is discarded.
        XCTAssertEqual(engine.evaluate(input(snapshot: backlit, t: 1.3))?.id, "light.backlit")
        XCTAssertEqual(engine.evaluate(input(snapshot: backlit, t: 3.0))?.id, "light.backlit")
    }

    func testPersistentNewTipSwitchesAfterCooldownAndMinimumDisplay() {
        var engine = CoachEngine()
        let backlit = backlitSnapshot()
        let calmWithTilt = TestFixtures.snapshot(intent: .general)
        let tiltedMotion = TestFixtures.motion(roll: 5)

        XCTAssertNil(engine.evaluate(input(snapshot: backlit, t: 0.0)))
        XCTAssertEqual(engine.evaluate(input(snapshot: backlit, t: 0.5))?.id, "light.backlit")

        // New candidate starts at 0.6 and stays stable.
        XCTAssertEqual(engine.evaluate(input(snapshot: calmWithTilt, motion: tiltedMotion, t: 0.6))?.id, "light.backlit")
        XCTAssertEqual(engine.evaluate(input(snapshot: calmWithTilt, motion: tiltedMotion, t: 1.5))?.id, "light.backlit")

        // Stable for >1.0s but the current tip has only been visible for 1.15s (< 1.8s).
        XCTAssertEqual(engine.evaluate(input(snapshot: calmWithTilt, motion: tiltedMotion, t: 1.65))?.id, "light.backlit")

        // At 2.35s: held 1.85s, cooled down 1.85s, pending stable 1.75s -> switch.
        let switched = engine.evaluate(input(snapshot: calmWithTilt, motion: tiltedMotion, t: 2.35))
        XCTAssertEqual(switched?.id, "angle.horizon.left")
    }

    func testTipClearsOnlyAfterStabilityWindow() {
        var engine = CoachEngine()
        let backlit = backlitSnapshot()
        let calm = TestFixtures.snapshot(intent: .general)

        XCTAssertNil(engine.evaluate(input(snapshot: backlit, t: 0.0)))
        XCTAssertEqual(engine.evaluate(input(snapshot: backlit, t: 0.5))?.id, "light.backlit")

        // At 1.8s the clear candidate has only been pending for 1.2s (< 1.3s) and the tip
        // has been displayed for 1.3s (< 1.8s), so it stays.
        XCTAssertEqual(engine.evaluate(input(snapshot: calm, t: 0.6))?.id, "light.backlit")
        XCTAssertEqual(engine.evaluate(input(snapshot: calm, t: 1.8))?.id, "light.backlit")

        XCTAssertNil(engine.evaluate(input(snapshot: calm, t: 2.6)))
    }
}
