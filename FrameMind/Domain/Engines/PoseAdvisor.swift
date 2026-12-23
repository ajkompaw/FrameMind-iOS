import Foundation

/// Picks pose plans from the bundled library based on the current scene intent and
/// selected style, plus the style's curated pose IDs.
enum PoseAdvisor {
    static func suggestions(
        for intent: SceneIntent,
        style: PhotoStyle,
        knowledge: PhotographerKnowledgeBase = .bundled,
        limit: Int = 4
    ) -> [PosePreset] {
        guard !knowledge.poses.isEmpty, limit > 0 else { return [] }

        let intentKey = intent.rawValue
        let styleKey = style.rawValue
        let curatedPoseIDs = Set(knowledge.stylePrior(for: style)?.poseIDs ?? [])

        let scored = knowledge.poses.enumerated().map { index, pose in
            (pose: pose, score: score(pose, intentKey: intentKey, styleKey: styleKey, curated: curatedPoseIDs), index: index)
        }

        let sorted = scored.sorted { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.0001 { return lhs.score > rhs.score }
            return lhs.index < rhs.index
        }

        return sorted.prefix(limit).map { $0.pose }
    }

    static func topSuggestion(
        for intent: SceneIntent,
        style: PhotoStyle,
        knowledge: PhotographerKnowledgeBase = .bundled
    ) -> PosePreset? {
        suggestions(for: intent, style: style, knowledge: knowledge, limit: 1).first
    }

    static func score(
        _ pose: PosePreset,
        intentKey: String,
        styleKey: String,
        curated: Set<String>
    ) -> Double {
        var score = 0.0
        if pose.bestFor.contains("ANY") { score += 1.0 }
        if pose.bestFor.contains(intentKey) { score += 3.0 }
        if pose.styles.contains(styleKey) { score += 2.0 }
        if curated.contains(pose.id) { score += 1.0 }
        return score
    }
}
