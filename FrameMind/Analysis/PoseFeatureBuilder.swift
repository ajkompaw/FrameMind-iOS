import CoreGraphics
import Foundation

/// Mirrors `Training/features.py` exactly. The Core ML pose ranker consumes a 63-float
/// vector: 24 scene-context values followed by 13 torso-normalized body joints
/// (x, y, visible) in `jointOrder`.
enum PoseFeatureBuilder {
    static let contextDimension = 24
    static let poseDimension = 39
    static let featureDimension = contextDimension + poseDimension
    static let guideWidth = 900.0
    static let guideHeight = 1200.0

    /// Same order as `ENV_KINDS` in Python (`EnvironmentKind.allCases`).
    static let environmentKinds: [EnvironmentKind] = [
        .nature, .urban, .beach, .cafe, .indoor, .night, .stage, .plain, .unknown
    ]

    /// Same order as `JOINT_ORDER` in Python. Shoulders and hips must stay included
    /// because the torso normalizer uses them.
    static let jointOrder: [BodyJoint] = [
        .nose,
        .leftShoulder, .rightShoulder,
        .leftElbow, .rightElbow,
        .leftWrist, .rightWrist,
        .leftHip, .rightHip,
        .leftKnee, .rightKnee,
        .leftAnkle, .rightAnkle
    ]

    // MARK: - Context vector

    static func contextVector(
        environment: EnvironmentKind,
        peopleCount: Int,
        coverage: Double,
        centerX: Double,
        width: Double,
        height: Double
    ) -> [Float] {
        var vector = [Float](repeating: 0, count: contextDimension)

        let envIndex = environmentKinds.firstIndex(of: environment) ?? environmentKinds.count - 1
        vector[envIndex] = 1

        let peopleBucket: Int
        if peopleCount <= 1 {
            peopleBucket = 0
        } else if peopleCount == 2 {
            peopleBucket = 1
        } else {
            peopleBucket = 2
        }
        vector[9 + peopleBucket] = 1

        let cov = clamp(coverage, 0, 1)
        let frameBucket: Int
        if cov >= 0.72 {
            frameBucket = 0
        } else if cov >= 0.40 {
            frameBucket = 1
        } else {
            frameBucket = 2
        }
        vector[12 + frameBucket] = 1

        let cx = clamp(centerX, 0, 1)
        let openIndex: Int
        if cx < 0.42 {
            openIndex = 1 // subject on the left -> open space on the right
        } else if cx > 0.58 {
            openIndex = 0 // subject on the right -> open space on the left
        } else {
            openIndex = 2
        }
        vector[15 + openIndex] = 1

        let aspect = width / max(height, 1e-6)
        let orientation: Int
        if aspect < 0.9 {
            orientation = 0
        } else if aspect <= 1.1 {
            orientation = 1
        } else {
            orientation = 2
        }
        vector[18 + orientation] = 1

        vector[21] = Float(cov)
        vector[22] = Float(min(max(Double(peopleCount), 0), 6) / 6.0)
        vector[23] = Float(clamp(abs(cx - 0.5) * 2.0, 0, 1))
        return vector
    }

    static func contextVector(for snapshot: SceneSnapshot) -> [Float] {
        let box = snapshot.primaryPose?.boundingBox
            ?? snapshot.primaryFace?.boundingBox
            ?? VisionRect(x: 0.25, y: 0.20, width: 0.50, height: 0.55)
        return contextVector(
            environment: snapshot.surroundings.environment,
            peopleCount: max(snapshot.subjectCount, 1),
            coverage: Double(box.height),
            centerX: Double(box.midX),
            width: Double(snapshot.imageSize.width),
            height: Double(snapshot.imageSize.height)
        )
    }

    // MARK: - Pose vector

    /// Normalizes keypoints from the bundled library (top-left normalized, 0...1)
    /// using the guide frame dimensions recorded in the training pipeline.
    static func poseVector(
        for pose: PosePreset,
        frameWidth: Double = guideWidth,
        frameHeight: Double = guideHeight
    ) -> [Float] {
        var pixel: [BodyJoint: (x: Double, y: Double)] = [:]
        for (key, point) in pose.keypoints {
            guard let joint = BodyJoint(rawValue: key) else { continue }
            pixel[joint] = (point.x * frameWidth, point.y * frameHeight)
        }
        return normalizePose(pixel: pixel, frameWidth: frameWidth, frameHeight: frameHeight)
    }

    static func features(for pose: PosePreset, context: [Float]) -> [Float] {
        context + poseVector(for: pose)
    }

    static func normalizePose(
        pixel: [BodyJoint: (x: Double, y: Double)],
        frameWidth: Double,
        frameHeight: Double
    ) -> [Float] {
        let shoulderPoints = [BodyJoint.leftShoulder, .rightShoulder].compactMap { pixel[$0] }
        let hipPoints = [BodyJoint.leftHip, .rightHip].compactMap { pixel[$0] }
        let shoulderMid = mean(shoulderPoints)
        let hipMid = mean(hipPoints)
        let minScale = 0.08 * frameHeight

        let centerX: Double
        let centerY: Double
        let scale: Double
        if let shoulderMid, let hipMid {
            centerX = (shoulderMid.x + hipMid.x) / 2
            centerY = (shoulderMid.y + hipMid.y) / 2
            let dx = shoulderMid.x - hipMid.x
            let dy = shoulderMid.y - hipMid.y
            scale = max((dx * dx + dy * dy).squareRoot(), minScale)
        } else if let only = shoulderMid ?? hipMid {
            centerX = only.x
            centerY = only.y
            scale = 0.30 * frameHeight
        } else {
            centerX = frameWidth / 2
            centerY = frameHeight / 2
            scale = 0.30 * frameHeight
        }

        var vector: [Float] = []
        vector.reserveCapacity(poseDimension)
        for joint in jointOrder {
            guard let point = pixel[joint] else {
                vector.append(contentsOf: [0, 0, 0])
                continue
            }
            let x = clamp((point.x - centerX) / scale, -4, 4)
            let y = clamp((point.y - centerY) / scale, -4, 4)
            vector.append(Float(roundTo6(x)))
            vector.append(Float(roundTo6(y)))
            vector.append(1)
        }
        return vector
    }

    // MARK: - Helpers

    private static func mean(_ points: [(x: Double, y: Double)]) -> (x: Double, y: Double)? {
        guard !points.isEmpty else { return nil }
        let x = points.reduce(0.0) { $0 + $1.x } / Double(points.count)
        let y = points.reduce(0.0) { $0 + $1.y } / Double(points.count)
        return (x, y)
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }

    private static func roundTo6(_ value: Double) -> Double {
        (value * 1_000_000).rounded() / 1_000_000
    }
}
