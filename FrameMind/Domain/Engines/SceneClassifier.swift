import CoreGraphics
import Foundation

struct SceneClassificationInput: Sendable, Equatable {
    var poseCount: Int
    var faceCount: Int
    var primaryFaceHeightRatio: Double?
    var primaryBodyHeightRatio: Double?
    var hasVisibleAnkles: Bool
    var hasVisibleKnees: Bool
    var lighting: LightingMetrics
    /// Primary face height divided by primary body height, when both are available.
    var headToBodyRatio: Double?

    var peopleCount: Int { max(poseCount, faceCount) }

    init(
        poseCount: Int = 0,
        faceCount: Int = 0,
        primaryFaceHeightRatio: Double? = nil,
        primaryBodyHeightRatio: Double? = nil,
        hasVisibleAnkles: Bool = false,
        hasVisibleKnees: Bool = false,
        lighting: LightingMetrics = .neutral,
        headToBodyRatio: Double? = nil
    ) {
        self.poseCount = poseCount
        self.faceCount = faceCount
        self.primaryFaceHeightRatio = primaryFaceHeightRatio
        self.primaryBodyHeightRatio = primaryBodyHeightRatio
        self.hasVisibleAnkles = hasVisibleAnkles
        self.hasVisibleKnees = hasVisibleKnees
        self.lighting = lighting
        self.headToBodyRatio = headToBodyRatio
    }
}

/// Pure scene rules, kept free of Vision so they can be tested exhaustively.
enum SceneClassifier {
    static func classify(_ input: SceneClassificationInput) -> SceneIntent {
        let people = input.peopleCount

        // Strong lighting problems win: they change the best style more than framing does.
        if people > 0 && input.lighting.isBacklit {
            return .backlit
        }
        if input.lighting.isLowLight {
            return .lowLight
        }
        guard people > 0 else { return .general }
        if people >= 2 { return .groupShot }

        let bodyHeight = input.primaryBodyHeightRatio ?? 0
        let faceHeight = input.primaryFaceHeightRatio ?? 0
        let headToBody = input.headToBodyRatio ?? 0

        // A small head relative to a tall body box also indicates a full-body frame,
        // even on a device without reliable ankle joints.
        let looksFullBody = bodyHeight >= 0.72
            || (input.hasVisibleAnkles && bodyHeight >= 0.45)
            || (input.hasVisibleKnees && bodyHeight >= 0.62)
            || (headToBody > 0 && headToBody < 0.115 && bodyHeight >= 0.5)
        if looksFullBody { return .portraitFull }

        // A head that dominates the body box (close-up / head-and-shoulders) or a
        // large face in the frame is a close-up portrait.
        let looksCloseup = faceHeight >= 0.20
            || (headToBody >= 0.30 && faceHeight >= 0.10)
            || (faceHeight >= 0.15 && bodyHeight > 0 && bodyHeight < 0.42)
            || (faceHeight == 0 && bodyHeight > 0 && bodyHeight < 0.34)
        if looksCloseup { return .portraitCloseup }

        return .portraitHalf
    }

    /// 0...1 heuristic blending centering, subject size relative to the intent's target
    /// and headroom. It is stored alongside each capture so the feedback loop can
    /// remember looks that scored well (or were liked despite a low score).
    static func compositionScore(box: VisionRect?, targetHeight: Double) -> Double {
        guard let box, box.width > 0, box.height > 0 else { return 0.55 }

        let centerX = Double(box.midX)
        let centerY = Double(1 - box.midY)
        let top = Double(1 - box.maxY)
        let height = Double(box.height)

        let dx = (centerX - 0.5) / 0.5
        let dy = (centerY - 0.5) / 0.5
        let centerScore = max(0, 1 - (dx * dx + dy * dy).squareRoot() * 0.9)

        let target = max(targetHeight, 0.15)
        let sizeScore = max(0, 1 - abs(height - target) / target * 0.9)

        let headroomScore: Double
        if top < 0.015 {
            headroomScore = 0.35
        } else if top > 0.34 {
            headroomScore = max(0.35, 1 - (top - 0.34) * 1.8)
        } else {
            headroomScore = 1.0
        }

        let score = 0.42 * centerScore + 0.40 * sizeScore + 0.18 * headroomScore
        return min(max(score, 0), 1)
    }
}
