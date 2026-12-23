import Foundation

/// Coarse time-of-day buckets used to rank aesthetic ideas. They are intentionally
/// simple so the app needs no location or weather permissions.
enum Daypart: String, Sendable, CaseIterable {
    case morning
    case midday
    case goldenHour
    case night

    static func from(hour: Int) -> Daypart {
        switch ((hour % 24) + 24) % 24 {
        case 5...10: return .morning
        case 11...15: return .midday
        case 16...19: return .goldenHour
        default: return .night
        }
    }
}

struct AestheticInput: Sendable, Equatable {
    let intent: SceneIntent
    let style: PhotoStyle
    let lighting: LightingCondition
    let hour: Int

    var daypart: Daypart { Daypart.from(hour: hour) }
}

/// Ranks the bundled aesthetic ideas for the current scene, style, lighting and time
/// of day. Ideas, like looks and poses, are provenance-tagged to the knowledge base.
enum AestheticAdvisor {
    static func suggestions(
        for input: AestheticInput,
        knowledge: PhotographerKnowledgeBase = .bundled,
        limit: Int = 5
    ) -> [AestheticIdea] {
        let scored = knowledge.aestheticIdeas.enumerated().map { index, idea in
            (idea: idea, score: score(idea, for: input), index: index)
        }
        let sorted = scored.sorted { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.0001 { return lhs.score > rhs.score }
            return lhs.index < rhs.index
        }
        return sorted.prefix(max(0, limit)).map { $0.idea }
    }

    /// Exposed for tests and for the Lookbook's "why this?" caption.
    static func score(_ idea: AestheticIdea, for input: AestheticInput) -> Double {
        var score = 0.0

        if idea.bestFor.contains("ANY") { score += 1.0 }
        if idea.bestFor.contains(input.intent.rawValue) { score += 3.0 }

        if idea.styles.contains(input.style.rawValue) { score += 2.0 }

        if idea.lighting.contains("ANY") { score += 0.5 }
        if idea.lighting.contains(input.lighting.rawValue) { score += 1.0 }

        let daypart = input.daypart.rawValue
        if idea.dayparts.contains("ANY") { score += 0.25 }
        if idea.dayparts.contains(daypart) { score += 0.75 }

        return score
    }
}
