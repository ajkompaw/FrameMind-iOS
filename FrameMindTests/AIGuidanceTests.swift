import CoreGraphics
import Foundation
import XCTest
@testable import FrameMind

// MARK: - Helpers

private func makeSurroundings(
    _ environment: EnvironmentKind,
    outfit: OutfitClass = .unknown
) -> SurroundingsInfo {
    let guesses: [OutfitGuess] = outfit == .unknown
        ? []
        : [OutfitGuess(kind: outfit, confidence: 0.9, evidence: ["test"])]
    return SurroundingsInfo(
        environment: environment,
        environmentConfidence: 0.9,
        labels: [],
        outfits: guesses
    )
}

private func makeComposition(
    lines: [LeadingLine] = [],
    vanishing: CGPoint? = nil,
    symmetry: Double = 0.2,
    naturalFrame: Bool = false,
    openSide: OpenSide = .center,
    brightestPoint: CGPoint = CGPoint(x: 0.5, y: 0.6),
    brightestSide: OpenSide = .center
) -> CompositionInfo {
    CompositionInfo(
        leadingLines: lines,
        vanishingPoint: vanishing,
        symmetryScore: symmetry,
        symmetryAxisX: symmetry >= 0.72 ? 0.5 : nil,
        hasNaturalFrame: naturalFrame,
        openSide: openSide,
        brightestPoint: brightestPoint,
        shadowCoverage: 0,
        detectedShadowSide: .center,
        brightestSide: brightestSide,
        subjectOnThird: false,
        score: 0.8,
        summary: "test composition"
    )
}

private func personPose() -> SubjectPose {
    TestFixtures.pose(
        box: VisionRect(x: 0.56, y: 0.18, width: 0.26, height: 0.62),
        joints: [
            .leftShoulder: TestFixtures.joint(0.64, 0.68),
            .rightShoulder: TestFixtures.joint(0.74, 0.68),
            .leftHip: TestFixtures.joint(0.65, 0.48),
            .rightHip: TestFixtures.joint(0.73, 0.48)
        ]
    )
}

private func makeEyes(
    gazeX: Double = 0,
    gazeY: Double = 0,
    openness: Double = 0.8,
    closed: Bool = false
) -> FaceEyes {
    FaceEyes(
        leftCenter: CGPoint(x: 0.45, y: 0.70),
        rightCenter: CGPoint(x: 0.55, y: 0.70),
        leftPupil: CGPoint(x: 0.45 + gazeX * 0.015, y: 0.70 + gazeY * 0.01),
        rightPupil: CGPoint(x: 0.55 + gazeX * 0.015, y: 0.70 + gazeY * 0.01),
        openness: openness,
        gazeX: gazeX,
        gazeY: gazeY,
        isClosed: closed
    )
}

private func makeSun(
    placement: SunPlacement,
    point: CGPoint = CGPoint(x: 0.9, y: 0.68),
    shadowSide: OpenSide = .left
) -> SunInsight {
    SunInsight(
        placement: placement,
        source: .location,
        altitudeDegrees: 30,
        azimuthDegrees: 180,
        overlayPoint: point,
        shadowSide: shadowSide,
        title: "Test sun",
        instruction: "Test sun instruction",
        poseHint: "Test pose hint",
        reason: "Test",
        isHarsh: placement == .overhead,
        confidence: 0.9
    )
}

private func utcDate(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.minute = minute
    return calendar.date(from: components)!
}

// MARK: - Surroundings

final class SurroundingsClassifierTests: XCTestCase {
    func testCostumeAndStageLabelsBecomeCosplayAndStage() {
        let info = SurroundingsClassifier.classify(labels: [
            SceneLabel(identifier: "costume", confidence: 0.82),
            SceneLabel(identifier: "stage", confidence: 0.7),
            SceneLabel(identifier: "street scene", confidence: 0.3),
            SceneLabel(identifier: "hoodie", confidence: 0.45)
        ])
        XCTAssertEqual(info.environment, .stage)
        XCTAssertEqual(info.outfit, .cosplay)
        XCTAssertGreaterThan(info.environmentConfidence, 0.7)
        XCTAssertTrue(info.dominantOutfit?.evidence.contains("costume") == true)
    }

    func testBusinessSuitBecomesFormalInUrbanScene() {
        let info = SurroundingsClassifier.classify(labels: [
            SceneLabel(identifier: "business suit", confidence: 0.78),
            SceneLabel(identifier: "city street", confidence: 0.66)
        ])
        XCTAssertEqual(info.environment, .urban)
        XCTAssertEqual(info.outfit, .formal)
    }

    func testOutdoorFamilyAndEmptyLabels() {
        let beach = SurroundingsClassifier.classify(labels: [
            SceneLabel(identifier: "ocean", confidence: 0.7),
            SceneLabel(identifier: "sandy beach", confidence: 0.9)
        ])
        XCTAssertEqual(beach.environment, .beach)

        let unknown = SurroundingsClassifier.classify(labels: [])
        XCTAssertEqual(unknown.environment, .unknown)
        XCTAssertEqual(unknown.outfit, .unknown)
    }
}

// MARK: - Composition

final class CompositionAnalyzerTests: XCTestCase {
    private func diagonalGrid(columns: Int = 48, rows: Int = 64) -> [Double] {
        var grid = [Double](repeating: 0.15, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let boundary = Double(row) * Double(columns - 1) / Double(rows - 1)
                grid[row * columns + column] = Double(column) > boundary ? 0.88 : 0.16
            }
        }
        return grid
    }

    func testDiagonalEdgeProducesLeadingLineAndCompositionScore() {
        let columns = 48, rows = 64
        let info = CompositionAnalyzer.analyze(
            grid: diagonalGrid(columns: columns, rows: rows),
            columns: columns,
            rows: rows,
            subjectBox: VisionRect(x: 0.05, y: 0.15, width: 0.22, height: 0.6)
        )
        XCTAssertFalse(info.leadingLines.isEmpty, "Expected Hough to find the diagonal boundary")
        for line in info.leadingLines {
            XCTAssertGreaterThanOrEqual(line.length, 0.25)
            XCTAssertGreaterThan(line.strength, 0.3)
        }
        XCTAssertEqual(info.openSide, .right)
        XCTAssertGreaterThan(info.score, 0.55)
    }

    func testFlatGridIsSymmetricWithNoLeadingLines() {
        let columns = 48, rows = 64
        let info = CompositionAnalyzer.analyze(
            grid: [Double](repeating: 0.5, count: columns * rows),
            columns: columns,
            rows: rows,
            subjectBox: nil
        )
        XCTAssertTrue(info.leadingLines.isEmpty)
        XCTAssertNil(info.vanishingPoint)
        XCTAssertGreaterThan(info.symmetryScore, 0.95)
        XCTAssertEqual(info.symmetryAxisX, 0.5)
        XCTAssertEqual(info.summary.contains("No strong leading lines"), true)
    }

    func testBrightLeftHalfAndDoorwayLabel() {
        let columns = 48, rows = 64
        var grid = [Double](repeating: 0.2, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns where column < columns / 2 {
                grid[row * columns + column] = 0.9
            }
        }
        let info = CompositionAnalyzer.analyze(
            grid: grid,
            columns: columns,
            rows: rows,
            subjectBox: VisionRect(x: 0.72, y: 0.2, width: 0.2, height: 0.55),
            labels: [SceneLabel(identifier: "doorway", confidence: 0.6)]
        )
        XCTAssertEqual(info.brightestSide, .left)
        XCTAssertLessThan(info.brightestPoint.x, 0.5)
        XCTAssertTrue(info.hasNaturalFrame)
        XCTAssertEqual(info.openSide, .left)
        XCTAssertGreaterThan(info.shadowCoverage, 0.2)
        XCTAssertEqual(info.detectedShadowSide, .right)
    }
}

// MARK: - Gaze

final class GazeAdvisorTests: XCTestCase {
    func testCenteredEyesOnLensAreOnTarget() throws {
        let eyes = makeEyes(gazeX: 0.05, gazeY: 0.02)
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.55, width: 0.2, height: 0.22), eyes: eyes)
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            poses: [personPose()],
            composition: makeComposition()
        )
        let insight = try XCTUnwrap(GazeAdvisor.insight(snapshot: snapshot))
        XCTAssertEqual(insight.target.kind, .lens)
        XCTAssertEqual(insight.eyeCount, 2)
        XCTAssertFalse(insight.isBlinking)
        XCTAssertTrue(insight.isOnTarget)
        XCTAssertTrue(insight.cue.contains("locked"))
    }

    func testEyesLookingAwayAreOffTarget() throws {
        let eyes = makeEyes(gazeX: 0.9, gazeY: 0.2)
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.55, width: 0.2, height: 0.22), eyes: eyes)
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            poses: [personPose()],
            composition: makeComposition()
        )
        let insight = try XCTUnwrap(GazeAdvisor.insight(snapshot: snapshot))
        XCTAssertEqual(insight.target.kind, .lens)
        XCTAssertFalse(insight.isOnTarget)
        XCTAssertEqual(insight.cue, insight.target.instruction)
    }

    func testBlinkIsFlaggedWithSpecificCue() throws {
        let eyes = makeEyes(gazeX: 0, gazeY: 0, openness: 0.04, closed: true)
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.55, width: 0.2, height: 0.22), eyes: eyes)
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            poses: [personPose()]
        )
        let insight = try XCTUnwrap(GazeAdvisor.insight(snapshot: snapshot))
        XCTAssertTrue(insight.isBlinking)
        XCTAssertFalse(insight.isOnTarget)
        XCTAssertTrue(insight.cue.contains("Eyes closed"))
    }

    func testLeadingLineWinsAsLookTargetForWalkingPose() throws {
        let posePlan = try XCTUnwrap(PhotographerKnowledgeBase.bundled.pose(id: "walking"))
        let vanishing = CGPoint(x: 0.78, y: 0.62)
        let composition = makeComposition(
            lines: [LeadingLine(id: 0, start: CGPoint(x: 0.1, y: 0.1), end: vanishing, strength: 0.9)],
            vanishing: vanishing,
            openSide: .right
        )
        let face = TestFixtures.face(box: VisionRect(x: 0.25, y: 0.55, width: 0.2, height: 0.22), eyes: makeEyes())
        let snapshot = TestFixtures.snapshot(
            intent: .portraitFull,
            faces: [face],
            poses: [personPose()],
            composition: composition
        )
        let insight = try XCTUnwrap(GazeAdvisor.insight(snapshot: snapshot, sun: nil, posePlan: posePlan))
        XCTAssertEqual(insight.target.kind, .leadingLine)
        XCTAssertEqual(Double(insight.target.point.x), 0.78, accuracy: 0.001)
        XCTAssertEqual(Double(insight.target.point.y), 0.62, accuracy: 0.001)
    }

    func testSideSunTargetsTheLight() throws {
        let composition = makeComposition(brightestSide: .right, brightestPoint: CGPoint(x: 0.88, y: 0.68))
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [TestFixtures.face(box: VisionRect(x: 0.4, y: 0.55, width: 0.2, height: 0.22), eyes: makeEyes())],
            poses: [personPose()],
            surroundings: makeSurroundings(.urban, outfit: .casual),
            composition: composition
        )
        let sun = makeSun(placement: .sideRight, point: CGPoint(x: 0.9, y: 0.68), shadowSide: .left)
        let insight = try XCTUnwrap(GazeAdvisor.insight(snapshot: snapshot, sun: sun, posePlan: nil))
        XCTAssertEqual(insight.target.kind, .light)
        XCTAssertGreaterThan(insight.target.point.x, 0.8)
    }

    func testDynamicCosplayPoseLooksAlongActionLine() throws {
        let posePlan = try XCTUnwrap(PhotographerKnowledgeBase.bundled.pose(id: "dramaticCast"))
        let snapshot = TestFixtures.snapshot(
            intent: .portraitFull,
            faces: [TestFixtures.face(box: VisionRect(x: 0.4, y: 0.55, width: 0.2, height: 0.22), eyes: makeEyes())],
            poses: [personPose()]
        )
        let insight = try XCTUnwrap(GazeAdvisor.insight(snapshot: snapshot, sun: nil, posePlan: posePlan))
        XCTAssertEqual(insight.target.kind, .action)
        XCTAssertGreaterThan(insight.target.point.y, 0.75)
    }

    func testNoEyesStillReturnsATargetWithZeroEyeCount() throws {
        let face = TestFixtures.face(box: VisionRect(x: 0.4, y: 0.55, width: 0.2, height: 0.22), eyes: nil)
        let snapshot = TestFixtures.snapshot(intent: .portraitHalf, faces: [face], poses: [personPose()])
        let insight = try XCTUnwrap(GazeAdvisor.insight(snapshot: snapshot))
        XCTAssertNil(insight.eyes)
        XCTAssertEqual(insight.eyeCount, 0)
        XCTAssertFalse(insight.isOnTarget)
    }
}

// MARK: - Sun & shadow

final class SunAdvisorTests: XCTestCase {
    func testSolarMathAtEquatorEquinoxNoonIsNearlyOverhead() {
        let observation = SolarObservation(
            latitude: 0,
            longitude: 0,
            headingDegrees: 0,
            date: utcDate(year: 2026, month: 3, day: 20, hour: 12),
            utcOffsetHours: 0
        )
        let position = SolarMath.position(for: observation)
        XCTAssertGreaterThan(position.altitudeDegrees, 82)
        XCTAssertGreaterThanOrEqual(position.azimuthDegrees, 0)
        XCTAssertLessThan(position.azimuthDegrees, 360)
        XCTAssertTrue(position.isDaylight)
    }

    func testSolarMathLondonSummerNoonIsSouthAndAbout62Degrees() {
        let observation = SolarObservation(
            latitude: 51.5,
            longitude: 0,
            headingDegrees: 0,
            date: utcDate(year: 2026, month: 6, day: 21, hour: 12),
            utcOffsetHours: 1
        )
        let position = SolarMath.position(for: observation)
        XCTAssertEqual(position.altitudeDegrees, 62.0, accuracy: 2.5)
        XCTAssertEqual(position.azimuthDegrees, 180.0, accuracy: 12.0)
    }

    func testCompassHeadingMapsSunToPlacementAndShadow() {
        let base = SolarObservation(
            latitude: 0,
            longitude: 0,
            headingDegrees: 0,
            date: utcDate(year: 2026, month: 6, day: 21, hour: 8),
            utcOffsetHours: 0
        )
        let sunAzimuth = SolarMath.position(for: base).azimuthDegrees
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            poses: [personPose()],
            surroundings: makeSurroundings(.nature),
            composition: makeComposition(brightestSide: .center)
        )

        func insight(heading: Double) -> SunInsight {
            let observation = SolarObservation(
                latitude: 0,
                longitude: 0,
                headingDegrees: heading,
                date: base.date,
                utcOffsetHours: 0
            )
            return SunAdvisor.insight(snapshot: snapshot, solar: observation, pose: nil)
        }

        let back = insight(heading: sunAzimuth)
        XCTAssertEqual(back.placement, .back)
        XCTAssertEqual(back.source, .location)

        var opposite = sunAzimuth - 180
        opposite = opposite < 0 ? opposite + 360 : opposite
        let front = insight(heading: opposite)
        XCTAssertEqual(front.placement, .front)

        let right = insight(heading: sunAzimuth - 90)
        XCTAssertEqual(right.placement, .sideRight)
        XCTAssertEqual(right.shadowSide, .left)

        let left = insight(heading: sunAzimuth + 90)
        XCTAssertEqual(left.placement, .sideLeft)
        XCTAssertEqual(left.shadowSide, .right)
        XCTAssertTrue(left.instruction.contains("45"))
        XCTAssertLessThan(left.overlayPoint.x, 0.2)
    }

    func testHighSunRecommendsOpenShade() {
        let observation = SolarObservation(
            latitude: 20,
            longitude: 0,
            headingDegrees: 0,
            date: utcDate(year: 2026, month: 6, day: 21, hour: 12),
            utcOffsetHours: 0
        )
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            poses: [personPose()],
            surroundings: makeSurroundings(.nature)
        )
        let insight = SunAdvisor.insight(snapshot: snapshot, solar: observation, pose: nil)
        XCTAssertEqual(insight.placement, .overhead)
        XCTAssertTrue(insight.isHarsh)
        XCTAssertTrue(insight.instruction.contains("open shade"))
    }

    func testIndoorSceneUsesBrightSideInsteadOfSun() {
        let composition = makeComposition(
            brightestSide: .left,
            brightestPoint: CGPoint(x: 0.2, y: 0.7)
        )
        let snapshot = TestFixtures.snapshot(
            intent: .lowLight,
            poses: [personPose()],
            lighting: TestFixtures.lighting(condition: .balanced),
            surroundings: makeSurroundings(.cafe),
            composition: composition
        )
        let insight = SunAdvisor.insight(snapshot: snapshot, solar: nil, pose: nil)
        XCTAssertEqual(insight.placement, .indoor)
        XCTAssertEqual(insight.source, .image)
        XCTAssertEqual(insight.shadowSide, .right)
        XCTAssertEqual(Double(insight.overlayPoint.x), 0.2, accuracy: 0.001)
        XCTAssertTrue(insight.instruction.lowercased().contains("indoors"))
    }

    func testNightBelowHorizonUsesPracticalLight() {
        let observation = SolarObservation(
            latitude: 0,
            longitude: 0,
            headingDegrees: 0,
            date: utcDate(year: 2026, month: 6, day: 21, hour: 2),
            utcOffsetHours: 0
        )
        let snapshot = TestFixtures.snapshot(
            intent: .lowLight,
            poses: [personPose()],
            lighting: TestFixtures.lighting(condition: .lowLight, isLowLight: true),
            surroundings: makeSurroundings(.night)
        )
        let insight = SunAdvisor.insight(snapshot: snapshot, solar: observation, pose: nil)
        XCTAssertEqual(insight.placement, .belowHorizon)
        XCTAssertFalse((insight.altitudeDegrees ?? 1) > 0)
    }

    func testImageFallbackUsesBrightestSideAndBacklight() {
        var snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            poses: [personPose()],
            lighting: TestFixtures.lighting(condition: .balanced),
            surroundings: makeSurroundings(.urban),
            composition: makeComposition(brightestSide: .right, brightestPoint: CGPoint(x: 0.85, y: 0.6))
        )
        XCTAssertEqual(SunAdvisor.placementFromImage(snapshot), .sideRight)

        snapshot = TestFixtures.snapshot(
            intent: .backlit,
            poses: [personPose()],
            lighting: TestFixtures.lighting(condition: .backlit, isBacklit: true),
            surroundings: makeSurroundings(.nature)
        )
        XCTAssertEqual(SunAdvisor.placementFromImage(snapshot), .back)
    }
}

// MARK: - Pose ranker & dynamic keyframes

final class PoseRankerTests: XCTestCase {
    func testFormalOutfitRanksFormalPosesFirst() {
        let snapshot = TestFixtures.snapshot(
            intent: .portraitHalf,
            poses: [personPose()],
            surroundings: makeSurroundings(.urban, outfit: .formal)
        )
        let ranked = PoseRanker.rankedPoses(
            snapshot: snapshot,
            style: .cinematicHalfBody,
            sun: nil,
            knowledge: .bundled,
            limit: 6
        )
        XCTAssertFalse(ranked.isEmpty)
        XCTAssertTrue(["suitAdjust", "gownLine"].contains(ranked.first?.pose.id ?? ""), ranked.first?.pose.id ?? "nil")
    }

    func testCosplayOutfitOnStageRanksCharacterIdleFirst() {
        let snapshot = TestFixtures.snapshot(
            intent: .portraitFull,
            poses: [personPose()],
            surroundings: makeSurroundings(.stage, outfit: .cosplay),
            composition: makeComposition(
                lines: [LeadingLine(id: 0, start: CGPoint(x: 0.1, y: 0.1), end: CGPoint(x: 0.8, y: 0.7), strength: 0.9)],
                vanishing: CGPoint(x: 0.8, y: 0.7)
            )
        )
        let ranked = PoseRanker.rankedPoses(
            snapshot: snapshot,
            style: .candid,
            sun: nil,
            knowledge: .bundled,
            limit: 5
        )
        XCTAssertEqual(ranked.first?.pose.id, "cosplayIdle")
        XCTAssertTrue(ranked.contains { $0.pose.isDynamic })
    }

    func testModelScoresCanPromoteAPose() {
        let snapshot = TestFixtures.snapshot(intent: .general, poses: [])
        var scores: [String: Float] = [:]
        for pose in PhotographerKnowledgeBase.bundled.poses {
            scores[pose.id] = pose.id == "triangle" ? 1.0 : 0.0
        }
        let ranked = PoseRanker.rankedPoses(
            snapshot: snapshot,
            style: .softMinimal,
            sun: nil,
            knowledge: .bundled,
            modelScores: scores,
            limit: 4
        )
        XCTAssertEqual(ranked.first?.pose.id, "triangle")
        XCTAssertEqual(ranked.first?.modelScore, 1.0)
        XCTAssertTrue(ranked.first?.reasons.contains { $0.contains("Scene-pose model") } == true)
    }

    func testDynamicKeyframesInterpolateSmoothly() throws {
        let pose = try XCTUnwrap(PhotographerKnowledgeBase.bundled.pose(id: "jumpMidAir"))
        let frames = try XCTUnwrap(pose.keyframes)
        XCTAssertGreaterThanOrEqual(frames.count, 3)
        let first = try XCTUnwrap(frames[0]["leftWrist"])
        let second = try XCTUnwrap(frames[1]["leftWrist"])

        let atStart = try XCTUnwrap(PoseSkeleton.keypoints(for: pose, phase: 0)["leftWrist"])
        XCTAssertEqual(atStart.x, first.x, accuracy: 0.001)
        XCTAssertEqual(atStart.y, first.y, accuracy: 0.001)

        // Halfway between frame 0 and frame 1: phase = 0.5 / frameCount.
        let mid = try XCTUnwrap(PoseSkeleton.keypoints(for: pose, phase: 0.5 / Double(frames.count))["leftWrist"])
        XCTAssertEqual(mid.x, (first.x + second.x) / 2, accuracy: 0.01)
        XCTAssertEqual(mid.y, (first.y + second.y) / 2, accuracy: 0.01)

        let atBoundary = try XCTUnwrap(PoseSkeleton.keypoints(for: pose, phase: 1.0 / Double(frames.count))["leftWrist"])
        XCTAssertEqual(atBoundary.x, second.x, accuracy: 0.02)
        XCTAssertEqual(atBoundary.y, second.y, accuracy: 0.02)
    }
}

// MARK: - Coach integration

final class AIGuidanceCoachTests: XCTestCase {
    private let balanced = TestFixtures.lighting(condition: .balanced)

    private func snapshot(
        intent: SceneIntent = .portraitHalf,
        lighting: LightingMetrics? = nil,
        composition: CompositionInfo = .neutral,
        surroundings: SurroundingsInfo = .empty
    ) -> SceneSnapshot {
        let face = TestFixtures.face(box: VisionRect(x: 0.60, y: 0.64, width: 0.13, height: 0.14))
        return TestFixtures.snapshot(
            intent: intent,
            faces: [face],
            poses: [personPose()],
            lighting: lighting ?? balanced,
            surroundings: surroundings,
            composition: composition
        )
    }

    func testOffTargetGazeProducesGazeTipBeforePoseCue() throws {
        let base = snapshot()
        let eyes = makeEyes(gazeX: 0.9, gazeY: 0.2)
        let face = TestFixtures.face(box: VisionRect(x: 0.60, y: 0.64, width: 0.13, height: 0.14), eyes: eyes)
        let withEyes = TestFixtures.snapshot(
            intent: .portraitHalf,
            faces: [face],
            poses: [personPose()],
            lighting: balanced
        )
        let gaze = try XCTUnwrap(GazeAdvisor.insight(snapshot: withEyes))
        let input = CoachInput(
            snapshot: base,
            motion: TestFixtures.motion(),
            shutterDuration: 1.0 / 125.0,
            timestamp: 0,
            posePlan: PhotographerKnowledgeBase.bundled.pose(id: "triangle"),
            gaze: gaze
        )
        let tip = CoachEngine.candidateTip(for: input)
        XCTAssertEqual(tip?.category, .gaze)
        XCTAssertEqual(tip?.id, "gaze.lens")
        XCTAssertEqual(tip?.text, gaze.target.instruction)
    }

    func testBlinkProducesBlinkTip() {
        let eyes = makeEyes(openness: 0.04, closed: true)
        let gaze = GazeInsight(
            target: GazeTarget(kind: .lens, point: CGPoint(x: 0.5, y: 0.56), title: "The lens", instruction: "Look at the lens.", reason: "test", confidence: 0.8),
            eyes: eyes,
            eyeCount: 2,
            isBlinking: true,
            isOnTarget: false,
            cue: "Eyes closed"
        )
        let input = CoachInput(
            snapshot: snapshot(),
            motion: TestFixtures.motion(),
            shutterDuration: 1.0 / 125.0,
            timestamp: 0,
            posePlan: nil,
            gaze: gaze
        )
        let tip = CoachEngine.candidateTip(for: input)
        XCTAssertEqual(tip?.id, "gaze.blink")
        XCTAssertTrue(tip?.text.contains("Eyes closed") == true)
    }

    func testHighSunTipAppearsForPeople() {
        let input = CoachInput(
            snapshot: snapshot(lighting: TestFixtures.lighting(condition: .harsh)),
            motion: TestFixtures.motion(),
            shutterDuration: 1.0 / 125.0,
            timestamp: 0,
            sun: makeSun(placement: .overhead, point: CGPoint(x: 0.5, y: 0.93), shadowSide: .center)
        )
        let tip = CoachEngine.candidateTip(for: input)
        XCTAssertEqual(tip?.id, "sun.overhead")
        XCTAssertTrue(tip?.text.contains("open shade") == true)
    }

    func testSideSunTipAppears() {
        let input = CoachInput(
            snapshot: snapshot(surroundings: makeSurroundings(.nature)),
            motion: TestFixtures.motion(),
            shutterDuration: 1.0 / 125.0,
            timestamp: 0,
            sun: makeSun(placement: .sideLeft, shadowSide: .right)
        )
        let tip = CoachEngine.candidateTip(for: input)
        XCTAssertEqual(tip?.id, "sun.side.left")
        XCTAssertTrue(tip?.text.contains("45") == true)
    }

    func testIndoorLightTipAppearsForBrightSide() {
        let composition = makeComposition(brightestSide: .right)
        let input = CoachInput(
            snapshot: snapshot(composition: composition, surroundings: makeSurroundings(.cafe)),
            motion: TestFixtures.motion(),
            shutterDuration: 1.0 / 125.0,
            timestamp: 0,
            sun: makeSun(placement: .indoor, point: CGPoint(x: 0.88, y: 0.68), shadowSide: .left)
        )
        let tip = CoachEngine.candidateTip(for: input)
        XCTAssertEqual(tip?.id, "sun.indoor.right")
        XCTAssertTrue(tip?.text.contains("bright right") == true)
    }
}
