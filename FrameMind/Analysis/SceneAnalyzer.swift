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
    private let compositionAnalyzer = CompositionAnalyzer()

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
        let faces = Self.makeFaceInfos(
            rectangles: rectangleFaces,
            landmarks: landmarkFaces,
            imageSize: imageSize
        )

        // Body pose for up to a handful of people.
        let poses = await Self.detectPoses(in: pixelBuffer, orientation: orientation)

        // Surroundings: Apple Vision image classification labels, mapped to the
        // environment and outfit buckets shared with the trained pose ranker.
        let classificationLabels = await Self.classifySurroundings(in: pixelBuffer, orientation: orientation)
        let surroundings = SurroundingsClassifier.classify(observations: classificationLabels)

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

        // Composition: leading lines, vanishing point, symmetry, natural frame, open
        // side and the brightest area of the frame.
        let compositionSubjectBox: VisionRect?
        switch intent {
        case .portraitCloseup:
            compositionSubjectBox = primaryFace?.boundingBox ?? primaryPose?.boundingBox
        default:
            compositionSubjectBox = primaryPose?.boundingBox ?? primaryFace?.boundingBox
        }
        let composition = compositionAnalyzer.analyze(
            pixelBuffer: pixelBuffer,
            subjectBox: compositionSubjectBox,
            labels: surroundings.labels
        )

        // Optional depth-assisted 3D pose when the active format (or a LiDAR/TrueDepth
        // camera) makes it available. The pipeline calls this only on every Nth frame.
        var pose3D: Pose3DInsight?
        if include3DPose, !poses.isEmpty {
            pose3D = await Self.detectPose3D(in: pixelBuffer, orientation: orientation)
        }

        var snapshot = SceneSnapshot(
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
            pose3D: pose3D,
            surroundings: surroundings,
            composition: composition
        )
        snapshot.gaze = GazeAdvisor.insight(snapshot: snapshot)
        return snapshot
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

    private static func classifySurroundings(
        in pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation
    ) async -> [ClassificationObservation] {
        do {
            let request = ClassifyImageRequest()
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
        landmarks: [FaceObservation],
        imageSize: CGSize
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

            var eyes: FaceEyes?
            if hasLandmarks, let faceLandmarks = angleSource.landmarks {
                eyes = makeFaceEyes(
                    from: faceLandmarks,
                    box: angleSource.boundingBox.cgRect,
                    imageSize: imageSize
                )
            }

            return FaceInfo(
                id: index,
                boundingBox: rawBox.clamped(),
                yawDegrees: degrees(angleSource.yaw),
                pitchDegrees: degrees(angleSource.pitch),
                rollDegrees: degrees(angleSource.roll),
                confidence: face.confidence,
                hasLandmarks: hasLandmarks,
                eyes: eyes
            )
        }
    }

    /// Extracts eye centers, pupils, openness and a coarse gaze offset from Vision's
    /// 2D face landmarks. Landmark points are normalized to the face bounding box.
    private static func makeFaceEyes(
        from landmarks: FaceObservation.Landmarks2D,
        box: CGRect,
        imageSize: CGSize
    ) -> FaceEyes? {
        let leftPoints = imagePoints(landmarks.leftEye.points, in: box)
        let rightPoints = imagePoints(landmarks.rightEye.points, in: box)
        guard let leftCenter = centroid(leftPoints), let rightCenter = centroid(rightPoints) else {
            return nil
        }
        let leftPupil = centroid(imagePoints(landmarks.leftPupil.points, in: box))
        let rightPupil = centroid(imagePoints(landmarks.rightPupil.points, in: box))

        let leftShape = eyeShape(leftPoints, imageSize: imageSize)
        let rightShape = eyeShape(rightPoints, imageSize: imageSize)
        let averageAspect = (leftShape.aspect + rightShape.aspect) / 2.0
        let openness = min(max((averageAspect - 0.10) / 0.28, 0), 1)

        var horizontalGaps: [Double] = []
        var verticalGaps: [Double] = []
        if let leftPupil, leftShape.widthPixels > 0.0001 {
            horizontalGaps.append(Double(leftPupil.x - leftCenter.x) / (leftShape.widthPixels * 0.5))
            verticalGaps.append(Double(leftPupil.y - leftCenter.y) / max(leftShape.heightPixels, leftShape.widthPixels * 0.18))
        }
        if let rightPupil, rightShape.widthPixels > 0.0001 {
            horizontalGaps.append(Double(rightPupil.x - rightCenter.x) / (rightShape.widthPixels * 0.5))
            verticalGaps.append(Double(rightPupil.y - rightCenter.y) / max(rightShape.heightPixels, rightShape.widthPixels * 0.18))
        }
        let gazeX = clampDouble(average(horizontalGaps), -1, 1)
        let gazeY = clampDouble(average(verticalGaps), -1, 1)
        let pupilsMissing = leftPupil == nil && rightPupil == nil
        let isClosed = openness < 0.12 || (pupilsMissing && openness < 0.25)

        return FaceEyes(
            leftCenter: leftCenter,
            rightCenter: rightCenter,
            leftPupil: leftPupil,
            rightPupil: rightPupil,
            openness: openness,
            gazeX: gazeX,
            gazeY: gazeY,
            isClosed: isClosed
        )
    }

    private static func imagePoints(_ points: [NormalizedPoint], in box: CGRect) -> [CGPoint] {
        points.map { point in
            CGPoint(
                x: box.minX + CGFloat(point.x) * box.width,
                y: box.minY + CGFloat(point.y) * box.height
            )
        }
    }

    private static func centroid(_ points: [CGPoint]) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        var x: CGFloat = 0
        var y: CGFloat = 0
        for point in points {
            x += point.x
            y += point.y
        }
        let count = CGFloat(points.count)
        return CGPoint(x: x / count, y: y / count)
    }

    private static func eyeShape(_ points: [CGPoint], imageSize: CGSize) -> (widthPixels: Double, heightPixels: Double, aspect: Double) {
        guard let first = points.first else { return (0, 0, 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        let widthPixels = Double(maxX - minX) * Double(max(imageSize.width, 1))
        let heightPixels = Double(maxY - minY) * Double(max(imageSize.height, 1))
        let aspect = heightPixels / max(widthPixels, 0.0001)
        return (widthPixels, heightPixels, aspect)
    }

    private static func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func clampDouble(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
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
