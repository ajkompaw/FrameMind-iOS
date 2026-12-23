import Foundation

enum PreferenceSource: String, Sendable {
    /// A shutter press. `feedback` is 0 while pending, +1 for a like, -1 for a dislike.
    case capture
    /// The user manually picked a style pill, which counts as a weak acceptance signal.
    case stylePick
}

/// Value-type view of one stored learning event. Pure, Sendable and easy to unit test.
struct PreferenceSample: Sendable, Equatable {
    let scene: SceneIntent
    let style: PhotoStyle
    let source: PreferenceSource
    let feedback: Int
    let zoom: Double
    let exposureBias: Double
    let compositionScore: Double
    let createdAt: Date
}

struct ScenePreference: Sendable, Equatable, Identifiable {
    let scene: SceneIntent
    var eventCount: Int
    var captureCount: Int
    var stylePickCount: Int
    var likedCount: Int
    var dislikedCount: Int
    var likeRate: Double?
    var preferredStyle: PhotoStyle?
    /// `style.rawValue -> affinity` in -1...1.
    var styleAffinity: [String: Double]
    var preferredExposureBias: Double?
    var preferredZoom: Double?
    var averageCompositionScore: Double?
    var lastEventAt: Date?

    var id: String { scene.rawValue }

    init(
        scene: SceneIntent,
        eventCount: Int = 0,
        captureCount: Int = 0,
        stylePickCount: Int = 0,
        likedCount: Int = 0,
        dislikedCount: Int = 0,
        likeRate: Double? = nil,
        preferredStyle: PhotoStyle? = nil,
        styleAffinity: [String: Double] = [:],
        preferredExposureBias: Double? = nil,
        preferredZoom: Double? = nil,
        averageCompositionScore: Double? = nil,
        lastEventAt: Date? = nil
    ) {
        self.scene = scene
        self.eventCount = eventCount
        self.captureCount = captureCount
        self.stylePickCount = stylePickCount
        self.likedCount = likedCount
        self.dislikedCount = dislikedCount
        self.likeRate = likeRate
        self.preferredStyle = preferredStyle
        self.styleAffinity = styleAffinity
        self.preferredExposureBias = preferredExposureBias
        self.preferredZoom = preferredZoom
        self.averageCompositionScore = averageCompositionScore
        self.lastEventAt = lastEventAt
    }

    func affinity(for style: PhotoStyle) -> Double {
        styleAffinity[style.rawValue] ?? 0
    }
}

struct LearnedProfile: Sendable, Equatable {
    var scenes: [ScenePreference]
    var totalEvents: Int
    var totalCaptures: Int
    var totalRatedCaptures: Int
    var totalLiked: Int
    var totalStylePicks: Int

    static let empty = LearnedProfile(
        scenes: [],
        totalEvents: 0,
        totalCaptures: 0,
        totalRatedCaptures: 0,
        totalLiked: 0,
        totalStylePicks: 0
    )

    var isEmpty: Bool { totalEvents == 0 }

    var overallLikeRate: Double? {
        guard totalRatedCaptures > 0 else { return nil }
        return Double(totalLiked) / Double(totalRatedCaptures)
    }

    func preference(for intent: SceneIntent) -> ScenePreference? {
        scenes.first { $0.scene == intent }
    }

    /// How strongly the stored data should influence a future suggestion.
    /// Likes (+1.5) outweigh style picks (+0.6) and pending captures (+0.2);
    /// dislikes subtract (-1.0). Value preferences (EV / zoom) only use non-disliked
    /// captures so a rejected look does not drag future settings toward it.
    static func compute(from samples: [PreferenceSample]) -> LearnedProfile {
        guard !samples.isEmpty else { return .empty }

        let grouped = Dictionary(grouping: samples, by: \.scene)
        var scenes: [ScenePreference] = []

        for (scene, group) in grouped {
            let captures = group.filter { $0.source == .capture }
            let stylePicks = group.filter { $0.source == .stylePick }
            let liked = captures.filter { $0.feedback > 0 }.count
            let disliked = captures.filter { $0.feedback < 0 }.count
            let rated = liked + disliked

            var styleWeights: [PhotoStyle: Double] = [:]
            var positiveWeight = 0.0
            for sample in group {
                let weight = styleWeight(for: sample)
                styleWeights[sample.style, default: 0] += weight
                if weight > 0 { positiveWeight += weight }
            }
            let normalizer = max(1.0, positiveWeight)
            var affinity: [String: Double] = [:]
            var bestStyle: PhotoStyle?
            var bestWeight = 0.0
            for style in PhotoStyle.allCases {
                let weight = styleWeights[style] ?? 0
                affinity[style.rawValue] = min(max(weight / normalizer, -1.0), 1.0)
                if weight > bestWeight {
                    bestWeight = weight
                    bestStyle = style
                }
            }
            if bestWeight <= 0.05 { bestStyle = nil }

            var evWeighted = 0.0
            var evTotal = 0.0
            var zoomWeighted = 0.0
            var zoomTotal = 0.0
            for capture in captures where capture.feedback >= 0 {
                let weight = capture.feedback > 0 ? 1.5 : 0.5
                evWeighted += capture.exposureBias * weight
                evTotal += weight
                zoomWeighted += capture.zoom * weight
                zoomTotal += weight
            }

            let scores = captures.map(\.compositionScore)
            let averageScore = scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count)
            let lastEvent = group.map(\.createdAt).max()

            scenes.append(
                ScenePreference(
                    scene: scene,
                    eventCount: group.count,
                    captureCount: captures.count,
                    stylePickCount: stylePicks.count,
                    likedCount: liked,
                    dislikedCount: disliked,
                    likeRate: rated > 0 ? Double(liked) / Double(rated) : nil,
                    preferredStyle: bestStyle,
                    styleAffinity: affinity,
                    preferredExposureBias: evTotal > 0 ? rounded(evWeighted / evTotal) : nil,
                    preferredZoom: zoomTotal > 0 ? rounded(zoomWeighted / zoomTotal) : nil,
                    averageCompositionScore: averageScore.map(rounded),
                    lastEventAt: lastEvent
                )
            )
        }

        scenes.sort { lhs, rhs in
            if lhs.captureCount != rhs.captureCount { return lhs.captureCount > rhs.captureCount }
            if lhs.eventCount != rhs.eventCount { return lhs.eventCount > rhs.eventCount }
            return lhs.scene.rawValue < rhs.scene.rawValue
        }

        let captures = samples.filter { $0.source == .capture }
        let ratedCaptures = captures.filter { $0.feedback != 0 }
        let likedCaptures = captures.filter { $0.feedback > 0 }

        return LearnedProfile(
            scenes: scenes,
            totalEvents: samples.count,
            totalCaptures: captures.count,
            totalRatedCaptures: ratedCaptures.count,
            totalLiked: likedCaptures.count,
            totalStylePicks: samples.filter { $0.source == .stylePick }.count
        )
    }

    private static func styleWeight(for sample: PreferenceSample) -> Double {
        switch sample.source {
        case .stylePick:
            return 0.6
        case .capture:
            if sample.feedback > 0 { return 1.5 }
            if sample.feedback < 0 { return -1.0 }
            return 0.2
        }
    }

    private static func rounded(_ value: Double) -> Double {
        (value * 1000).rounded() / 1000
    }
}
