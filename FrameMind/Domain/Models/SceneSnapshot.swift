import CoreGraphics
import Foundation

/// A rectangle in Vision's normalized coordinate space: origin at the **bottom-left**
/// of the image, with `x` and `y` growing toward the right and upward.
///
/// Keeping this separate from `CGRect` makes the bottom-left vs. top-left conversion
/// explicit at the edges of the app.
struct VisionRect: Sendable, Equatable, Hashable {
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    static let full = VisionRect(x: 0, y: 0, width: 1, height: 1)

    init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    var minX: CGFloat { x }
    var maxX: CGFloat { x + width }
    var minY: CGFloat { y }
    var maxY: CGFloat { y + height }
    var midX: CGFloat { x + width / 2 }
    var midY: CGFloat { y + height / 2 }
    var area: CGFloat { max(width, 0) * max(height, 0) }

    /// Expands the rectangle by a fraction of its own size, then clamps to the unit square.
    func expanded(by factor: CGFloat) -> VisionRect {
        VisionRect(
            x: x - width * factor,
            y: y - height * factor,
            width: width * (1 + factor * 2),
            height: height * (1 + factor * 2)
        ).clamped()
    }

    func insetBy(dx: CGFloat, dy: CGFloat) -> VisionRect {
        VisionRect(
            x: x + dx,
            y: y + dy,
            width: width - dx * 2,
            height: height - dy * 2
        )
    }

    /// Intersection area over union area. Returns 0 when the boxes do not overlap.
    func intersectionOverUnion(with other: VisionRect) -> CGFloat {
        let interMinX = max(minX, other.minX)
        let interMinY = max(minY, other.minY)
        let interMaxX = min(maxX, other.maxX)
        let interMaxY = min(maxY, other.maxY)
        let interWidth = max(0, interMaxX - interMinX)
        let interHeight = max(0, interMaxY - interMinY)
        let intersection = interWidth * interHeight
        guard intersection > 0 else { return 0 }
        let union = area + other.area - intersection
        return union > 0 ? intersection / union : 0
    }

    /// Keeps the rectangle inside the normalized image square.
    func clamped() -> VisionRect {
        let clampedWidth = min(max(width, 0), 1)
        let clampedHeight = min(max(height, 0), 1)
        let clampedX = min(max(x, 0), 1 - clampedWidth)
        let clampedY = min(max(y, 0), 1 - clampedHeight)
        return VisionRect(x: clampedX, y: clampedY, width: clampedWidth, height: clampedHeight)
    }
}

// MARK: - Body pose

enum BodyJoint: String, CaseIterable, Sendable {
    case nose
    case neck
    case leftEye
    case rightEye
    case leftEar
    case rightEar
    case leftShoulder
    case rightShoulder
    case leftElbow
    case rightElbow
    case leftWrist
    case rightWrist
    case leftHip
    case rightHip
    case leftKnee
    case rightKnee
    case leftAnkle
    case rightAnkle
    case root
}

struct JointPoint: Sendable, Equatable {
    /// Normalized location in Vision space (bottom-left origin).
    let location: CGPoint
    let confidence: Float

    var isReliable: Bool { confidence >= 0.3 }
}

struct SubjectPose: Sendable, Equatable, Identifiable {
    let id: Int
    let boundingBox: VisionRect
    let joints: [BodyJoint: JointPoint]
    let confidence: Float

    func joint(_ name: BodyJoint, minimumConfidence: Float = 0.3) -> JointPoint? {
        guard let joint = joints[name], joint.confidence >= minimumConfidence else { return nil }
        return joint
    }

    var hasVisibleAnkles: Bool {
        joint(.leftAnkle) != nil || joint(.rightAnkle) != nil
    }

    var hasVisibleKnees: Bool {
        joint(.leftKnee) != nil || joint(.rightKnee) != nil
    }

    var hasVisibleHips: Bool {
        joint(.leftHip) != nil || joint(.rightHip) != nil
    }

    var reliableJointCount: Int {
        joints.values.filter(\.isReliable).count
    }

    func withID(_ newID: Int) -> SubjectPose {
        SubjectPose(id: newID, boundingBox: boundingBox, joints: joints, confidence: confidence)
    }
}

// MARK: - Faces

struct FaceInfo: Sendable, Equatable, Identifiable {
    let id: Int
    let boundingBox: VisionRect
    let yawDegrees: Double
    let pitchDegrees: Double
    let rollDegrees: Double
    let confidence: Float
    let hasLandmarks: Bool
    /// Eye centers, pupils and openness when Vision's landmark request returned eyes.
    let eyes: FaceEyes?

    init(
        id: Int,
        boundingBox: VisionRect,
        yawDegrees: Double,
        pitchDegrees: Double,
        rollDegrees: Double,
        confidence: Float,
        hasLandmarks: Bool,
        eyes: FaceEyes? = nil
    ) {
        self.id = id
        self.boundingBox = boundingBox
        self.yawDegrees = yawDegrees
        self.pitchDegrees = pitchDegrees
        self.rollDegrees = rollDegrees
        self.confidence = confidence
        self.hasLandmarks = hasLandmarks
        self.eyes = eyes
    }

    var center: CGPoint { CGPoint(x: boundingBox.midX, y: boundingBox.midY) }
}

// MARK: - Optional depth-backed 3D insight

struct Pose3DInsight: Sendable, Equatable {
    let personCount: Int
    let estimatedHeightMeters: Double?
    let rootDistanceMeters: Double?
}

// MARK: - Snapshot

/// Everything the on-device pipeline knows about one analyzed frame.
struct SceneSnapshot: Sendable, Equatable {
    /// Monotonic timestamp from `CACurrentMediaTime()`.
    let timestamp: TimeInterval
    /// Size of the *oriented* video buffer Vision analyzed.
    let imageSize: CGSize
    /// True when the front camera is active. Vision sees unmirrored buffers, while
    /// the preview layer mirrors them, so overlays must mirror X.
    let isMirrored: Bool
    let faces: [FaceInfo]
    let poses: [SubjectPose]
    let primaryFace: FaceInfo?
    let primaryPose: SubjectPose?
    let subjectCount: Int
    let lighting: LightingMetrics
    let intent: SceneIntent
    let compositionScore: Double
    let pose3D: Pose3DInsight?
    /// What Vision's image classifier reads about the place and outfit.
    let surroundings: SurroundingsInfo
    /// Leading lines, vanishing point, symmetry, natural frame and brightest side.
    let composition: CompositionInfo
    /// Eye/look insight computed without a pose plan; the view model refreshes it
    /// whenever the active pose plan changes.
    var gaze: GazeInsight?

    init(
        timestamp: TimeInterval,
        imageSize: CGSize,
        isMirrored: Bool,
        faces: [FaceInfo],
        poses: [SubjectPose],
        primaryFace: FaceInfo?,
        primaryPose: SubjectPose?,
        subjectCount: Int,
        lighting: LightingMetrics,
        intent: SceneIntent,
        compositionScore: Double,
        pose3D: Pose3DInsight? = nil,
        surroundings: SurroundingsInfo = .empty,
        composition: CompositionInfo = .neutral,
        gaze: GazeInsight? = nil
    ) {
        self.timestamp = timestamp
        self.imageSize = imageSize
        self.isMirrored = isMirrored
        self.faces = faces
        self.poses = poses
        self.primaryFace = primaryFace
        self.primaryPose = primaryPose
        self.subjectCount = subjectCount
        self.lighting = lighting
        self.intent = intent
        self.compositionScore = compositionScore
        self.pose3D = pose3D
        self.surroundings = surroundings
        self.composition = composition
        self.gaze = gaze
    }

    var hasPeople: Bool { subjectCount > 0 }

    /// Primary face that carries usable eye landmarks, or the primary face itself.
    var eyes: FaceEyes? {
        primaryFace?.eyes ?? faces.compactMap(\.eyes).first
    }

    /// Face box when available, otherwise the body box.
    var primaryBox: VisionRect? {
        primaryFace?.boundingBox ?? primaryPose?.boundingBox
    }

    var primaryFaceHeightRatio: Double? {
        primaryFace.map { Double($0.boundingBox.height) }
    }

    var primaryBodyHeightRatio: Double? {
        primaryPose.map { Double($0.boundingBox.height) }
    }

    static let empty = SceneSnapshot(
        timestamp: 0,
        imageSize: CGSize(width: 3, height: 4),
        isMirrored: false,
        faces: [],
        poses: [],
        primaryFace: nil,
        primaryPose: nil,
        subjectCount: 0,
        lighting: .neutral,
        intent: .general,
        compositionScore: 0.55
    )
}
