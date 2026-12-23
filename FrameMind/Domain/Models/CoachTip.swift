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

    var shutterRisk: Bool {
        ShutterSafety.isAtRisk(shutterDuration)
    }
}
