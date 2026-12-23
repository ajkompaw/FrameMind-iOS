import Foundation

enum LightingCondition: String, Codable, CaseIterable, Sendable {
    case balanced
    case lowLight
    case backlit
    case harsh
    case overexposed
    case underexposed

    var displayName: String {
        switch self {
        case .balanced: return "Light OK"
        case .lowLight: return "Low light"
        case .backlit: return "Backlit"
        case .harsh: return "Harsh light"
        case .overexposed: return "Too bright"
        case .underexposed: return "A bit dark"
        }
    }

    var isWarning: Bool { self != .balanced }
}

/// Luma summary for one frame. All values are normalized to 0...1.
struct LightingMetrics: Sendable, Equatable {
    var meanLuma: Double
    var subjectLuma: Double?
    var backgroundLuma: Double
    var highlightClip: Double
    var shadowCrush: Double
    /// 24 bins, normalized so the tallest bin is 1.0 (ready to draw).
    var histogram: [Double]
    var condition: LightingCondition
    var isBacklit: Bool
    var isLowLight: Bool
    var suggestedExposureBias: Double

    init(
        meanLuma: Double = 0.5,
        subjectLuma: Double? = nil,
        backgroundLuma: Double = 0.5,
        highlightClip: Double = 0,
        shadowCrush: Double = 0,
        histogram: [Double] = Array(repeating: 0, count: 24),
        condition: LightingCondition = .balanced,
        isBacklit: Bool = false,
        isLowLight: Bool = false,
        suggestedExposureBias: Double = 0
    ) {
        self.meanLuma = meanLuma
        self.subjectLuma = subjectLuma
        self.backgroundLuma = backgroundLuma
        self.highlightClip = highlightClip
        self.shadowCrush = shadowCrush
        self.histogram = histogram
        self.condition = condition
        self.isBacklit = isBacklit
        self.isLowLight = isLowLight
        self.suggestedExposureBias = suggestedExposureBias
    }

    /// Positive when the background is brighter than the subject.
    var subjectContrast: Double {
        backgroundLuma - (subjectLuma ?? meanLuma)
    }

    var isOverexposed: Bool {
        highlightClip > 0.16 || meanLuma > 0.86
    }

    static let neutral = LightingMetrics()
}
