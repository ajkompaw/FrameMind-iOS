import Foundation

struct StyleSuggestion: Identifiable, Sendable, Equatable {
    let style: PhotoStyle
    let score: Double
    let isLearnedFavorite: Bool

    var id: String { style.rawValue }
}

/// Ranks styles for the current scene.
///
/// 1. Base weights come from the bundled `PhotographerKnowledgeBase`
///    (`intentStyleWeights`), compiled from photographer guides, trend reports and
///    open-dataset evidence. If the knowledge base is unavailable, the fallback
///    ranking in `SceneIntent.baseStyleIDs` is used.
/// 2. The on-device `LearnedProfile` then nudges styles the user has liked or picked.
enum StyleRecommender {
    private static let fallbackScores: [Double] = [1.0, 0.9, 0.82, 0.76, 0.7, 0.64, 0.58, 0.52, 0.46, 0.4, 0.34, 0.28, 0.22]

    static func suggestions(
        for intent: SceneIntent,
        profile: LearnedProfile,
        limit: Int = 3,
        knowledge: PhotographerKnowledgeBase = .bundled
    ) -> [StyleSuggestion] {
        let baseIDs = intent.baseStyleIDs
        let preference = profile.preference(for: intent)
        var scores: [PhotoStyle: Double] = [:]

        for style in PhotoStyle.allCases {
            let base: Double
            if let curatedWeight = knowledge.weight(for: style, intent: intent) {
                base = curatedWeight
            } else if let index = baseIDs.firstIndex(of: style) {
                base = fallbackScores[min(index, fallbackScores.count - 1)]
            } else {
                base = 0.20 + intrinsicFit(style, intent) * 0.16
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

    /// Secondary fit for styles missing from both the knowledge base and an intent's
    /// fallback list.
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
