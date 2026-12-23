import CoreGraphics
import XCTest
@testable import FrameMind

final class AutoTunerTests: XCTestCase {
    private func input(
        snapshot: SceneSnapshot,
        style: PhotoStyle,
        hardware: CameraHardwareState = TestFixtures.hardware(),
        learned: ScenePreference? = nil,
        t: TimeInterval,
        stylePrior: StylePrior? = nil
    ) -> AutoTuneInput {
        AutoTuneInput(
            snapshot: snapshot,
            style: style,
            hardware: hardware,
            learned: learned,
            timestamp: t,
            stylePrior: stylePrior
        )
    }

    func testFirstEvaluationCommitsZoomExposureAndFocus() throws {
        let backlit = TestFixtures.lighting(
            condition: .backlit,
            mean: 0.45,
            subject: 0.25,
            background: 0.7,
            isBacklit: true,
            suggestedBias: 0.8
        )
        let face = TestFixtures.face(box: VisionRect(x: 0.35, y: 0.55, width: 0.25, height: 0.22))
        let snapshot = TestFixtures.snapshot(intent: .portraitCloseup, faces: [face], lighting: backlit)

        var tuner = AutoTuner()
        let output = tuner.evaluate(
            input(snapshot: snapshot, style: .cinematicHalfBody, hardware: TestFixtures.hardware(), t: 0)
        )

        let zoom = try XCTUnwrap(output.targetZoom)
        XCTAssertEqual(zoom, 1.65, accuracy: 0.001)

        let ev = try XCTUnwrap(output.exposureBias)
        XCTAssertEqual(ev, 0.8, accuracy: 0.001)

        let focus = try XCTUnwrap(output.focusTargetPreviewNormalized)
        XCTAssertEqual(focus.x, 0.475, accuracy: 0.0001)
        XCTAssertEqual(focus.y, 0.34, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(output.focusImageSize), snapshot.imageSize)

        XCTAssertFalse(output.shutterRisk)
        XCTAssertNil(output.shutterWarning)
    }

    func testZoomChangeRequiresHysteresisAndStableCandidate() throws {
        let smallFace = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.4, width: 0.2, height: 0.13))
        let largeFace = TestFixtures.face(box: VisionRect(x: 0.35, y: 0.35, width: 0.3, height: 0.30))
        let smallSnapshot = TestFixtures.snapshot(intent: .portraitCloseup, faces: [smallFace])
        let largeSnapshot = TestFixtures.snapshot(intent: .portraitCloseup, faces: [largeFace])
        let style = PhotoStyle.cleanHeadshot

        var tuner = AutoTuner()
        let initial = try XCTUnwrap(
            tuner.evaluate(input(snapshot: smallSnapshot, style: style, t: 0)).targetZoom
        )
        XCTAssertEqual(initial, 2.30, accuracy: 0.001)

        // New scene candidate appears at t=1.0. It must be stable for 1.2s.
        let atAppearance = try XCTUnwrap(
            tuner.evaluate(input(snapshot: largeSnapshot, style: style, t: 1.0)).targetZoom
        )
        XCTAssertEqual(atAppearance, initial, accuracy: 0.001)

        let midPending = try XCTUnwrap(
            tuner.evaluate(input(snapshot: largeSnapshot, style: style, t: 1.5)).targetZoom
        )
        XCTAssertEqual(midPending, initial, accuracy: 0.001)

        let beforeStable = try XCTUnwrap(
            tuner.evaluate(input(snapshot: largeSnapshot, style: style, t: 2.15)).targetZoom
        )
        XCTAssertEqual(beforeStable, initial, accuracy: 0.001)

        let committed = try XCTUnwrap(
            tuner.evaluate(input(snapshot: largeSnapshot, style: style, t: 2.25)).targetZoom
        )
        XCTAssertEqual(committed, 2.05, accuracy: 0.001)
    }

    func testLearnedExposureBiasPullsTarget() throws {
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.4, width: 0.2, height: 0.14))
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            lighting: TestFixtures.lighting()
        )

        let lowPreference = ScenePreference(scene: .portraitHalf, preferredExposureBias: -0.5)
        let highPreference = ScenePreference(scene: .portraitHalf, preferredExposureBias: 1.0)

        var lowTuner = AutoTuner()
        var highTuner = AutoTuner()
        let low = try XCTUnwrap(
            lowTuner.evaluate(
                input(snapshot: snapshot, style: .cinematicHalfBody, learned: lowPreference, t: 0)
            ).exposureBias
        )
        let high = try XCTUnwrap(
            highTuner.evaluate(
                input(snapshot: snapshot, style: .cinematicHalfBody, learned: highPreference, t: 0)
            ).exposureBias
        )

        XCTAssertEqual(high, 0.4, accuracy: 0.001)
        XCTAssertGreaterThan(high - low, 0.3)
    }

    func testExposureTargetRespectsHardwareBounds() throws {
        let backlit = TestFixtures.lighting(
            condition: .backlit,
            mean: 0.46,
            subject: 0.25,
            background: 0.72,
            isBacklit: true,
            suggestedBias: 0.8
        )
        let face = TestFixtures.face(box: VisionRect(x: 0.35, y: 0.55, width: 0.25, height: 0.22))
        let snapshot = TestFixtures.snapshot(intent: .backlit, faces: [face], lighting: backlit)

        var hardware = TestFixtures.hardware()
        hardware.maxExposureBias = 0.2

        var tuner = AutoTuner()
        let ev = try XCTUnwrap(
            tuner.evaluate(input(snapshot: snapshot, style: .candid, hardware: hardware, t: 0)).exposureBias
        )

        XCTAssertEqual(ev, 0.2, accuracy: 0.001)
        XCTAssertLessThanOrEqual(ev, hardware.maxExposureBias)
    }

    func testFrontCameraZoomIsCapped() throws {
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.4, width: 0.2, height: 0.13))
        let snapshot = TestFixtures.snapshot(intent: .portraitCloseup, faces: [face])

        var hardware = TestFixtures.hardware()
        hardware.position = .front
        hardware.maxZoom = 5

        var tuner = AutoTuner()
        let zoom = try XCTUnwrap(
            tuner.evaluate(input(snapshot: snapshot, style: .cleanHeadshot, hardware: hardware, t: 0)).targetZoom
        )

        XCTAssertEqual(zoom, 1.55, accuracy: 0.001)
        XCTAssertLessThanOrEqual(zoom, hardware.maxZoom)
    }

    func testShutterRiskFlagAndWarningFollowHardwareShutter() throws {
        let snapshot = TestFixtures.snapshot(intent: .general)

        var riskyHardware = TestFixtures.hardware()
        riskyHardware.shutterDuration = 1.0 / 15.0
        var riskTuner = AutoTuner()
        let risky = riskTuner.evaluate(
            input(snapshot: snapshot, style: .street, hardware: riskyHardware, t: 0)
        )
        XCTAssertTrue(risky.shutterRisk)
        XCTAssertTrue(risky.shutterWarning?.contains("Slow shutter") ?? false)

        var safeHardware = TestFixtures.hardware()
        safeHardware.shutterDuration = 1.0 / 125.0
        var safeTuner = AutoTuner()
        let safe = safeTuner.evaluate(
            input(snapshot: snapshot, style: .street, hardware: safeHardware, t: 0)
        )
        XCTAssertFalse(safe.shutterRisk)
        XCTAssertNil(safe.shutterWarning)
    }

    func testFocusEmittedOnlyAfterMeaningfulMoveAndStabilityWindow() throws {
        let faceA = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.5, width: 0.2, height: 0.22))
        let faceB = TestFixtures.face(box: VisionRect(x: 0.62, y: 0.5, width: 0.2, height: 0.22))
        let snapshotA = TestFixtures.snapshot(intent: .portraitCloseup, faces: [faceA])
        let snapshotB = TestFixtures.snapshot(intent: .portraitCloseup, faces: [faceB])
        let style = PhotoStyle.cinematicHalfBody

        var tuner = AutoTuner()
        let first = try XCTUnwrap(
            tuner.evaluate(input(snapshot: snapshotA, style: style, t: 0)).focusTargetPreviewNormalized
        )
        XCTAssertEqual(first.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(first.y, 0.39, accuracy: 0.0001)

        let sameSpot = tuner.evaluate(input(snapshot: snapshotA, style: style, t: 0.4))
        XCTAssertNil(sameSpot.focusTargetPreviewNormalized)

        let tooSoon = tuner.evaluate(input(snapshot: snapshotB, style: style, t: 0.8))
        XCTAssertNil(tooSoon.focusTargetPreviewNormalized, "0.8s is inside the 0.9s focus stability window")

        let moved = try XCTUnwrap(
            tuner.evaluate(input(snapshot: snapshotB, style: style, t: 1.0)).focusTargetPreviewNormalized
        )
        XCTAssertEqual(moved.x, 0.72, accuracy: 0.0001)
        XCTAssertEqual(moved.y, 0.39, accuracy: 0.0001)
    }

    func testFrontCameraFocusTargetIsMirrored() throws {
        let face = TestFixtures.face(box: VisionRect(x: 0.2, y: 0.4, width: 0.2, height: 0.22))
        let snapshot = TestFixtures.snapshot(intent: .portraitCloseup, faces: [face], mirrored: true)

        var hardware = TestFixtures.hardware()
        hardware.position = .front

        var tuner = AutoTuner()
        let focus = try XCTUnwrap(
            tuner.evaluate(input(snapshot: snapshot, style: .cinematicHalfBody, hardware: hardware, t: 0))
                .focusTargetPreviewNormalized
        )
        // Vision center x = 0.3 becomes 0.7 on the mirrored preview.
        XCTAssertEqual(focus.x, 0.7, accuracy: 0.0001)
        XCTAssertEqual(focus.y, 0.49, accuracy: 0.0001)
    }

    func testLowLightReducesZoomTowardStyleLowerBound() throws {
        let low = TestFixtures.lighting(condition: .lowLight, mean: 0.16, subject: 0.15, isLowLight: true, suggestedBias: 0.55)
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.5, width: 0.2, height: 0.16))
        let snapshot = TestFixtures.snapshot(intent: .lowLight, faces: [face], lighting: low)

        var tuner = AutoTuner()
        let output = tuner.evaluate(input(snapshot: snapshot, style: .lowLight, hardware: TestFixtures.hardware(), t: 0))
        let zoom = try XCTUnwrap(output.targetZoom)
        let ev = try XCTUnwrap(output.exposureBias)

        // Low-light style zoom range is 1.0...1.2 and starts at 10% into that range (1.02 -> 1.0 after 0.05 quantization).
        XCTAssertEqual(zoom, 1.0, accuracy: 0.06)
        XCTAssertGreaterThan(ev, 0.4)
    }

    func testStylePriorSuppliesEVTableAndZoomRange() throws {
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.4, width: 0.2, height: 0.24))
        let snapshot = TestFixtures.snapshot(
            intent: .portraitCloseup,
            faces: [face],
            lighting: TestFixtures.lighting()
        )
        let prior = StylePrior(
            style: PhotoStyle.cleanHeadshot.rawValue,
            lightingEV: ["balanced": 0.33],
            zoomRange: [1.4, 1.5],
            lookID: "look_clean_headshot",
            poseIDs: ["chinDown"],
            sourceIDs: ["unsplash_lite"],
            note: "test prior"
        )

        var tuner = AutoTuner()
        let output = tuner.evaluate(
            input(
                snapshot: snapshot,
                style: .cleanHeadshot,
                hardware: TestFixtures.hardware(),
                t: 0,
                stylePrior: prior
            )
        )

        // EV 0.33 quantizes to 0.3; zoom range 1.4...1.5 with a perfectly sized face
        // starts at the midpoint 1.45 instead of the style's generic 1.7...2.6 range.
        XCTAssertEqual(try XCTUnwrap(output.exposureBias), 0.3, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(output.targetZoom), 1.45, accuracy: 0.001)
    }
}
