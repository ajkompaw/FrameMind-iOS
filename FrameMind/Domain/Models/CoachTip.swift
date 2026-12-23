import CoreGraphics
import Foundation

enum CoachCategory: String, Sendable, CaseIterable {
    case lighting
    case angle
    case framing
    case pose

    /// SF Symbol shown in the single-line coaching pill.
    var symbol: String {
        switch self {
        case .lighting: return "sun.max.fill"
        case .angle: return "gyroscope"
        case .framing: return "viewfinder"
        case .pose: return "figure.arms.open"
        }
    }
}

/// One concise, actionable instruction. The engine guarantees at most one tip is
/// visible at a time.
struct CoachTip: Sendable, Equatable, Identifiable {
    let id: String
    let category: CoachCategory
    let text: String
    let symbol: String

    init(id: String, category: CoachCategory, text: String, symbol: String? = nil) {
        self.id = id
        self.category = category
        self.text = text
        self.symbol = symbol ?? category.symbol
    }
}

struct CoachInput: Sendable, Equatable {
    let snapshot: SceneSnapshot
    let motion: MotionSnapshot
    let shutterDuration: TimeInterval
    let timestamp: TimeInterval
    /// Optional active pose plan from the bundled pose library. When present, the
    /// coach uses its photographer-written cue once lighting, angle and framing pass.
    let posePlan: PosePreset?

    init(
        snapshot: SceneSnapshot,
        motion: MotionSnapshot,
        shutterDuration: TimeInterval,
        timestamp: TimeInterval,
        posePlan: PosePreset? = nil
    ) {
        self.snapshot = snapshot
        self.motion = motion
        self.shutterDuration = shutterDuration
        self.timestamp = timestamp
        self.posePlan = posePlan
    }

    var shutterRisk: Bool {
        ShutterSafety.isAtRisk(shutterDuration)
    }
}
