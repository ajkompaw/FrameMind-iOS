import Foundation

struct StyleSuggestion: Identifiable, Sendable, Equatable {
    let style: PhotoStyle
    let score: Double
    let isLearnedFavorite: Bool

    var id: String { style.rawValue }
}

/// Ranks styles for the current scene. Base rankings come from `SceneIntent`; the
/// on-device `LearnedProfile` then nudges styles the user has liked or picked before.
enum StyleRecommender {
    private static let baseScores: [Double] = [1.0, 0.78, 0.6, 0.45]

    static func suggestions(
        for intent: SceneIntent,
        profile: LearnedProfile,
        limit: Int = 3
    ) -> [StyleSuggestion] {
        let baseIDs = intent.baseStyleIDs
        let preference = profile.preference(for: intent)
        var scores: [PhotoStyle: Double] = [:]

        for style in PhotoStyle.allCases {
            let base: Double
            if let index = baseIDs.firstIndex(of: style) {
                base = baseScores[min(index, baseScores.count - 1)]
            } else {
                // Non-base styles can still surface when the user has a strong history
                // with them in this scene.
                base = 0.22 + intrinsicFit(style, intent) * 0.22
            }

            var score = base
            if let preference {
                score += preference.affinity(for: style) * 0.5
                if preference.preferredStyle == style { score += 0.12 }
            }
            scores[style] = min(max(score, 0), 1.6)
        }

        let sorted = PhotoStyle.allCases.sorted { lhs, rhs in
            let leftScore = scores[lhs] ?? 0
            let rightScore = scores[rhs] ?? 0
            if abs(leftScore - rightScore) > 0.0001 { return leftScore > rightScore }
            let leftIndex = baseIDs.firstIndex(of: lhs) ?? Int.max
            let rightIndex = baseIDs.firstIndex(of: rhs) ?? Int.max
            if leftIndex != rightIndex { return leftIndex < rightIndex }
            return lhs.rawValue < rhs.rawValue
        }

        return sorted.prefix(max(0, limit)).map { style in
            let affinity = preference?.affinity(for: style) ?? 0
            return StyleSuggestion(
                style: style,
                score: scores[style] ?? 0,
                isLearnedFavorite: affinity >= 0.3
            )
        }
    }

    /// Secondary fit for styles outside an intent's base list.
    private static func intrinsicFit(_ style: PhotoStyle, _ intent: SceneIntent) -> Double {
        switch (style, intent) {
        case (.ruleOfThirds, .portraitCloseup), (.ruleOfThirds, .backlit):
            return 0.8
        case (.candid, .general), (.street, .portraitFull), (.candid, .lowLight):
            return 0.7
        case (.cinematicHalfBody, .groupShot), (.candid, .groupShot):
            return 0.55
        case (.cleanHeadshot, .portraitHalf), (.cleanHeadshot, .backlit):
            return 0.4
        case (.lowLight, .general):
            return 0.2
        case (.fullBody, .portraitHalf):
            return 0.15
        default:
            return 0.1
        }
    }
}
