import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import QuartzCore
import simd
import Vision

/// Runs Apple's Swift-only Vision requests against a throttled video frame and turns
/// the raw observations into a single, UI-friendly `SceneSnapshot`.
///
/// The video data output connection follows `RotationCoordinator`'s preview angle, so
/// buffers arrive physically rotated to match what the user sees on screen. Vision is
/// called with `.up`. Front-camera buffers are not mirrored; `SceneSnapshot.isMirrored`
/// tells overlays to flip X.
struct SceneAnalyzer: Sendable {
    private let lightingAnalyzer = LightingAnalyzer()

    init() {}

    /// Buffers arrive physically rotated by the capture connection, so Vision always
    /// analyzes them as-is.
    private var orientation: CGImagePropertyOrientation { .up }

    func analyze(
        frame: AnalysisFrame,
        include3DPose: Bool = false
    ) async -> SceneSnapshot {
        let pixelBuffer = frame.pixelBuffer
        let isMirrored = frame.isFrontCamera
        let imageSize = CGSize(
            width: CVPixelBufferGetWidth(pixelBuffer),
            height: CVPixelBufferGetHeight(pixelBuffer)
        )

        // Face rectangles + landmarks. Landmark requests are seeded with rectangle
        // observations so both share the same detection; if rectangle detection returns
        // nothing, the landmark request runs its own face detection.
        let rectangleFaces = await Self.detectFaceRectangles(in: pixelBuffer, orientation: orientation)
        let landmarkFaces = await Self.detectFaceLandmarks(
            in: pixelBuffer,
            orientation: orientation,
            inputFaces: rectangleFaces
        )
        let faces = Self.makeFaceInfos(rectangles: rectangleFaces, landmarks: landmarkFaces)

        // Body pose for up to a handful of people.
        let poses = await Self.detectPoses(in: pixelBuffer, orientation: orientation)

        let primaryFace = faces.first
        let primaryPose = poses.first

        // Subject luma is sampled over the primary faces (expanded slightly); background
        // luma is everything else. Without faces, the upper body box is used.
        var sampleBoxes: [VisionRect] = faces.prefix(3).map { $0.boundingBox.expanded(by: 0.10) }
        if sampleBoxes.isEmpty, let pose = primaryPose {
            let box = pose.boundingBox
            sampleBoxes = [
                VisionRect(
                    x: box.x,
                    y: box.minY + box.height * 0.55,
                    width: box.width,
                    height: box.height * 0.45
                ).clamped()
            ]
        }
        let lighting = lightingAnalyzer.analyze(pixelBuffer: pixelBuffer, subjectBoxes: sampleBoxes)

        let headToBodyRatio: Double?
        if let face = primaryFace, let pose = primaryPose, pose.boundingBox.height > 0.001 {
            headToBodyRatio = Double(face.boundingBox.height / pose.boundingBox.height)
        } else {
            headToBodyRatio = nil
        }

        let classification = SceneClassificationInput(
            poseCount: poses.count,
            faceCount: faces.count,
            primaryFaceHeightRatio: primaryFace.map { Double($0.boundingBox.height) },
            primaryBodyHeightRatio: primaryPose.map { Double($0.boundingBox.height) },
            hasVisibleAnkles: primaryPose?.hasVisibleAnkles ?? false,
            hasVisibleKnees: primaryPose?.hasVisibleKnees ?? false,
            lighting: lighting,
            headToBodyRatio: headToBodyRatio
        )
        let intent = SceneClassifier.classify(classification)

        let compositionBox: VisionRect?
        switch intent {
        case .portraitCloseup:
            compositionBox = primaryFace?.boundingBox ?? primaryPose?.boundingBox
        default:
            compositionBox = primaryPose?.boundingBox ?? primaryFace?.boundingBox
        }
        let targetHeight: Double
        switch intent {
        case .portraitCloseup:
            targetHeight = primaryFace != nil ? 0.22 : 0.42
        case .portraitHalf:
            targetHeight = primaryPose != nil ? 0.60 : 0.26
        case .portraitFull:
            targetHeight = 0.82
        case .groupShot:
            targetHeight = primaryPose != nil ? 0.62 : 0.28
        case .lowLight, .backlit, .general:
            targetHeight = primaryPose != nil ? 0.58 : 0.26
        }
        let compositionScore = SceneClassifier.compositionScore(box: compositionBox, targetHeight: targetHeight)

        // Optional depth-assisted 3D pose when the active format (or a LiDAR/TrueDepth
        // camera) makes it available. The pipeline calls this only on every Nth frame.
        var pose3D: Pose3DInsight?
        if include3DPose, !poses.isEmpty {
            pose3D = await Self.detectPose3D(in: pixelBuffer, orientation: orientation)
        }

        return SceneSnapshot(
            timestamp: CACurrentMediaTime(),
            imageSize: imageSize,
            isMirrored: isMirrored,
            faces: faces,
            poses: poses,
            primaryFace: primaryFace,
            primaryPose: primaryPose,
            subjectCount: max(faces.count, poses.count),
            lighting: lighting,
            intent: intent,
            compositionScore: compositionScore,
            pose3D: pose3D
        )
    }

    // MARK: - Vision requests

    private static func detectFaceRectangles(
        in pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation
    ) async -> [FaceObservation] {
        do {
            let request = DetectFaceRectanglesRequest()
            return try await request.perform(on: pixelBuffer, orientation: orientation)
        } catch {
            return []
        }
    }

    private static func detectFaceLandmarks(
        in pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation,
        inputFaces: [FaceObservation]
    ) async -> [FaceObservation] {
        do {
            var request = DetectFaceLandmarksRequest()
            if !inputFaces.isEmpty {
                request.inputFaceObservations = inputFaces
            }
            return try await request.perform(on: pixelBuffer, orientation: orientation)
        } catch {
            return []
        }
    }

    private static func detectPoses(
        in pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation
    ) async -> [SubjectPose] {
        var request = DetectHumanBodyPoseRequest()
        request.detectsHands = false

        let observations: [HumanBodyPoseObservation]
        do {
            observations = try await request.perform(on: pixelBuffer, orientation: orientation)
        } catch {
            return []
        }

        var candidates: [SubjectPose] = []
        for observation in observations.prefix(8) {
            let rawJoints = observation.allJoints(in: nil)
            var joints: [BodyJoint: JointPoint] = [:]
            for (name, joint) in rawJoints {
                guard let bodyJoint = BodyJoint(visionName: name) else { continue }
                let location = CGPoint(
                    x: min(max(joint.location.x, 0), 1),
                    y: min(max(joint.location.y, 0), 1)
                )
                joints[bodyJoint] = JointPoint(location: location, confidence: joint.confidence)
            }

            let strongJoints = joints.values.filter { $0.confidence >= 0.25 }
            guard strongJoints.count >= 3 else { continue }

            let xs = strongJoints.map { Double($0.location.x) }
            let ys = strongJoints.map { Double($0.location.y) }
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { continue }

            let rawWidth = maxX - minX
            let rawHeight = maxY - minY
            let padX = max(rawWidth * 0.08, 0.02)
            let padY = max(rawHeight * 0.06, 0.02)
            let box = VisionRect(
                x: CGFloat(minX - padX),
                y: CGFloat(minY - padY),
                width: CGFloat(rawWidth + padX * 2),
                height: CGFloat(rawHeight + padY * 2)
            ).clamped()
            let confidence = strongJoints.reduce(Float(0)) { $0 + $1.confidence } / Float(strongJoints.count)

            candidates.append(
                SubjectPose(id: 0, boundingBox: box, joints: joints, confidence: confidence)
            )
        }

        let sorted = candidates.sorted { $0.boundingBox.area > $1.boundingBox.area }
        return sorted.enumerated().map { index, pose in pose.withID(index) }
    }

    private static func detectPose3D(
        in pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation
    ) async -> Pose3DInsight? {
        let request = DetectHumanBodyPose3DRequest()
        let fetched: [HumanBodyPose3DObservation]? = try? await request.perform(on: pixelBuffer, orientation: orientation)
        guard let observations = fetched, let first = observations.first else { return nil }

        let height = first.bodyHeight.converted(to: .meters).value
        let root = first.cameraRelativePosition(for: .root).columns.3
        let tx = Double(root.x)
        let ty = Double(root.y)
        let tz = Double(root.z)
        let distance = (tx * tx + ty * ty + tz * tz).squareRoot()

        return Pose3DInsight(
            personCount: observations.count,
            estimatedHeightMeters: (height.isFinite && height > 0.5 && height < 2.6) ? height : nil,
            rootDistanceMeters: (distance.isFinite && distance > 0.05 && distance < 25) ? distance : nil
        )
    }

    // MARK: - Mapping Vision observations to domain values

    private static func makeFaceInfos(
        rectangles: [FaceObservation],
        landmarks: [FaceObservation]
    ) -> [FaceInfo] {
        let source: [FaceObservation]
        if rectangles.isEmpty {
            source = landmarks.filter { $0.landmarks != nil }
        } else {
            source = rectangles
        }

        let sorted = source
            .sorted { area(of: $0.boundingBox.cgRect) > area(of: $1.boundingBox.cgRect) }
            .prefix(8)

        return sorted.enumerated().map { index, face in
            let rawBox = VisionRect(face.boundingBox.cgRect)
            var angleSource = face
            var hasLandmarks = face.landmarks != nil

            if !rectangles.isEmpty {
                let match = landmarks
                    .map { candidate -> (face: FaceObservation, overlap: CGFloat) in
                        let landmarkBox = VisionRect(candidate.boundingBox.cgRect)
                        return (candidate, rawBox.intersectionOverUnion(with: landmarkBox))
                    }
                    .max { $0.overlap < $1.overlap }
                if let match, match.overlap > 0.3 {
                    angleSource = match.face
                    hasLandmarks = match.face.landmarks != nil
                } else {
                    hasLandmarks = false
                }
            }

            return FaceInfo(
                id: index,
                boundingBox: rawBox.clamped(),
                yawDegrees: degrees(angleSource.yaw),
                pitchDegrees: degrees(angleSource.pitch),
                rollDegrees: degrees(angleSource.roll),
                confidence: face.confidence,
                hasLandmarks: hasLandmarks
            )
        }
    }

    private static func degrees(_ angle: Measurement<UnitAngle>) -> Double {
        let value = angle.converted(to: .degrees).value
        return value.isFinite ? value : 0
    }

    private static func area(of rect: CGRect) -> CGFloat {
        max(rect.width, 0) * max(rect.height, 0)
    }
}

private extension BodyJoint {
    init?(visionName name: HumanBodyPoseObservation.JointName) {
        switch name {
        case .nose: self = .nose
        case .neck: self = .neck
        case .leftEye: self = .leftEye
        case .rightEye: self = .rightEye
        case .leftEar: self = .leftEar
        case .rightEar: self = .rightEar
        case .leftShoulder: self = .leftShoulder
        case .rightShoulder: self = .rightShoulder
        case .leftElbow: self = .leftElbow
        case .rightElbow: self = .rightElbow
        case .leftWrist: self = .leftWrist
        case .rightWrist: self = .rightWrist
        case .leftHip: self = .leftHip
        case .rightHip: self = .rightHip
        case .leftKnee: self = .leftKnee
        case .rightKnee: self = .rightKnee
        case .leftAnkle: self = .leftAnkle
        case .rightAnkle: self = .rightAnkle
        case .root: self = .root
        default: return nil
        }
    }
}
