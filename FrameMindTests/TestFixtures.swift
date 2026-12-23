import CoreGraphics
import Foundation
@testable import FrameMind

enum TestFixtures {
    static let imageSize = CGSize(width: 900, height: 1200)

    static func lighting(
        condition: LightingCondition = .balanced,
        mean: Double = 0.5,
        subject: Double? = 0.5,
        background: Double = 0.5,
        highlightClip: Double = 0,
        shadowCrush: Double = 0,
        isBacklit: Bool = false,
        isLowLight: Bool = false,
        suggestedBias: Double = 0
    ) -> LightingMetrics {
        LightingMetrics(
            meanLuma: mean,
            subjectLuma: subject,
            backgroundLuma: background,
            highlightClip: highlightClip,
            shadowCrush: shadowCrush,
            histogram: Array(repeating: 0.4, count: 24),
            condition: condition,
            isBacklit: isBacklit,
            isLowLight: isLowLight,
            suggestedExposureBias: suggestedBias
        )
    }

    static func face(
        id: Int = 0,
        box: VisionRect,
        yaw: Double = 0,
        pitch: Double = 0,
        roll: Double = 0,
        hasLandmarks: Bool = true,
        eyes: FaceEyes? = nil
    ) -> FaceInfo {
        FaceInfo(
            id: id,
            boundingBox: box,
            yawDegrees: yaw,
            pitchDegrees: pitch,
            rollDegrees: roll,
            confidence: 0.9,
            hasLandmarks: hasLandmarks,
            eyes: eyes
        )
    }

    static func pose(
        id: Int = 0,
        box: VisionRect,
        joints: [BodyJoint: JointPoint] = [:]
    ) -> SubjectPose {
        SubjectPose(id: id, boundingBox: box, joints: joints, confidence: 0.9)
    }

    static func joint(_ x: CGFloat, _ y: CGFloat, confidence: Float = 0.9) -> JointPoint {
        JointPoint(location: CGPoint(x: x, y: y), confidence: confidence)
    }

    static func snapshot(
        intent: SceneIntent,
        faces: [FaceInfo] = [],
        poses: [SubjectPose] = [],
        lighting: LightingMetrics = TestFixtures.lighting(),
        compositionScore: Double = 0.8,
        imageSize: CGSize = TestFixtures.imageSize,
        mirrored: Bool = false,
        surroundings: SurroundingsInfo = .empty,
        composition: CompositionInfo = .neutral,
        gaze: GazeInsight? = nil
    ) -> SceneSnapshot {
        SceneSnapshot(
            timestamp: 1,
            imageSize: imageSize,
            isMirrored: mirrored,
            faces: faces,
            poses: poses,
            primaryFace: faces.first,
            primaryPose: poses.first,
            subjectCount: max(faces.count, poses.count),
            lighting: lighting,
            intent: intent,
            compositionScore: compositionScore,
            surroundings: surroundings,
            composition: composition,
            gaze: gaze
        )
    }

    static func hardware(
        zoom: CGFloat = 1.0,
        exposureBias: Float = 0,
        shutter: Double = 1.0 / 125.0,
        position: CameraPosition = .back,
        manualExposure: Bool = false
    ) -> CameraHardwareState {
        var state = CameraHardwareState()
        state.zoom = zoom
        state.minZoom = 1.0
        state.maxZoom = 5.0
        state.exposureBias = exposureBias
        state.minExposureBias = -2.0
        state.maxExposureBias = 2.0
        state.shutterDuration = shutter
        state.position = position
        state.manualExposureEnabled = manualExposure
        return state
    }

    static func motion(
        roll: Double = 0,
        tilt: Double = 0,
        available: Bool = true
    ) -> MotionSnapshot {
        MotionSnapshot(
            isAvailable: available,
            rollDegrees: roll,
            cameraTiltDegrees: tilt,
            timestamp: 0
        )
    }
}
