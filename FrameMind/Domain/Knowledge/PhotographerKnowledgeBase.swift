import CoreGraphics
import Foundation

// MARK: - Sources & evidence

/// A real-world source used to compile a rule, look, pose or idea in the bundled
/// knowledge base. Every preset references one or more of these IDs.
struct KnowledgeSource: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let author: String
    let year: String
    let url: String
    let kind: String
    let license: String
    let usedFor: String
}

/// Aggregate statistic derived from an open dataset. Only aggregates are bundled;
/// source images are never redistributed with the app.
struct DatasetEvidence: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let sourceID: String
    let summary: String
    let metrics: [String: Double]
}

// MARK: - Looks (auto filters)

/// Parameters for `PhotoGrader`'s Core Image pipeline. Values are intentionally
/// gentle: the goal is a photographic starting point, not an extreme filter.
struct FilterRecipe: Codable, Sendable, Equatable {
    /// Exposure lift in stops (CIExposureAdjust).
    var exposureEV: Double
    /// CIColorControls brightness offset (0 = neutral).
    var brightness: Double
    /// CIColorControls contrast multiplier (1 = neutral).
    var contrast: Double
    /// CIColorControls saturation multiplier (1 = neutral).
    var saturation: Double
    /// CIVibrance amount (-1...1, 0 = neutral).
    var vibrance: Double
    /// -1...1; positive adds red / removes blue.
    var warmth: Double
    /// -1...1; positive shifts toward magenta, negative toward green.
    var tint: Double
    /// 0...1 highlight bloom strength.
    var bloom: Double
    /// 0...1 film grain strength.
    var grain: Double
    /// 0...1 corner darkening.
    var vignette: Double
    /// 0...1 lifted blacks / matte fade.
    var fade: Double

    static let neutral = FilterRecipe(
        exposureEV: 0,
        brightness: 0,
        contrast: 1,
        saturation: 1,
        vibrance: 0,
        warmth: 0,
        tint: 0,
        bloom: 0,
        grain: 0,
        vignette: 0,
        fade: 0
    )

    /// Short human-readable summary for look cards, e.g. "+0.2 EV · warm · glow".
    var summary: String {
        var parts: [String] = []
        if abs(exposureEV) >= 0.03 {
            parts.append(String(format: "%+.1f EV", exposureEV))
        }
        if warmth > 0.12 {
            parts.append("warm")
        } else if warmth < -0.08 {
            parts.append("cool")
        }
        if abs(tint) > 0.12 {
            parts.append(tint > 0 ? "magenta" : "green")
        }
        if contrast > 1.1 {
            parts.append("contrast")
        } else if contrast < 0.97 {
            parts.append("soft")
        }
        if saturation < 0.9 {
            parts.append("muted")
        }
        if vibrance > 0.16 {
            parts.append("vivid")
        }
        if bloom > 0.25 {
            parts.append("glow")
        }
        if grain > 0.25 {
            parts.append("grain")
        }
        if vignette > 0.2 {
            parts.append("vignette")
        }
        if fade > 0.12 {
            parts.append("faded")
        }
        if parts.isEmpty {
            parts.append("clean")
        }
        return parts.prefix(3).joined(separator: " · ")
    }
}

/// A named auto-filter look and the style it belongs to.
struct LookPreset: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let style: String
    let vibe: String
    let symbol: String
    /// Hex swatch colors used for the look card gradient.
    let swatch: [String]
    let recipe: FilterRecipe
    let sourceIDs: [String]
    let note: String
}

// MARK: - Style priors

/// Bundle-driven priors for one photo style: EV bias per lighting condition, display
/// zoom range, its default look and preferred pose plans.
struct StylePrior: Codable, Identifiable, Sendable, Equatable {
    /// `PhotoStyle.rawValue`.
    let style: String
    /// `LightingCondition.rawValue -> exposure bias (EV)`.
    let lightingEV: [String: Double]
    /// `[min, max]` display zoom (1.0 = wide lens).
    let zoomRange: [Double]
    let lookID: String
    let poseIDs: [String]
    let sourceIDs: [String]
    let note: String

    var id: String { style }

    var zoomRangeValue: ClosedRange<CGFloat>? {
        guard zoomRange.count == 2, zoomRange[0] > 0, zoomRange[0] < zoomRange[1] else { return nil }
        return CGFloat(zoomRange[0])...CGFloat(zoomRange[1])
    }
}

// MARK: - Poses

/// A normalized keypoint inside a pose guide frame. Origin is top-left, with `x` and
/// `y` in 0...1. Keys in `PosePreset.keypoints` are `BodyJoint.rawValue` strings.
struct PosePoint: Codable, Sendable, Equatable {
    let x: Double
    let y: Double
}

struct PosePreset: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let vibe: String
    let symbol: String
    /// Scene intents this pose suits (`SceneIntent.rawValue` or `"ANY"`).
    let bestFor: [String]
    /// Photo styles this pose suits (`PhotoStyle.rawValue`).
    let styles: [String]
    /// Longer instruction shown on the pose card.
    let instruction: String
    /// Short cue the single-line coach can show when the pose category wins.
    let coachingCue: String
    let cameraHint: String?
    let avoid: String
    /// `BodyJoint.rawValue -> normalized position within the guide frame`.
    let keypoints: [String: PosePoint]
    let sourceIDs: [String]
    /// Pose family (`PoseFamily.rawValue`).
    let family: String?
    /// Designed camera angle (`PoseAngleClass.rawValue`).
    let angleClass: String?
    /// Walk, spin, jump, run, dance, sweep, land, cast, hairFlip — nil for still poses.
    let motion: String?
    /// Outfit families this pose was authored for (`casual`, `formal`, `street`, ...).
    let outfits: [String]?
    /// Environments this pose was authored for (`urban`, `nature`, `beach`, ...).
    let environments: [String]?
    /// Optional animated keyframes (each a `BodyJoint.rawValue -> PosePoint` map).
    let keyframes: [[String: PosePoint]]?

    init(
        id: String,
        name: String,
        vibe: String,
        symbol: String,
        bestFor: [String],
        styles: [String],
        instruction: String,
        coachingCue: String,
        cameraHint: String?,
        avoid: String,
        keypoints: [String: PosePoint],
        sourceIDs: [String],
        family: String? = nil,
        angleClass: String? = nil,
        motion: String? = nil,
        outfits: [String]? = nil,
        environments: [String]? = nil,
        keyframes: [[String: PosePoint]]? = nil
    ) {
        self.id = id
        self.name = name
        self.vibe = vibe
        self.symbol = symbol
        self.bestFor = bestFor
        self.styles = styles
        self.instruction = instruction
        self.coachingCue = coachingCue
        self.cameraHint = cameraHint
        self.avoid = avoid
        self.keypoints = keypoints
        self.sourceIDs = sourceIDs
        self.family = family
        self.angleClass = angleClass
        self.motion = motion
        self.outfits = outfits
        self.environments = environments
        self.keyframes = keyframes
    }

    var poseFamily: PoseFamily {
        PoseFamily(rawValue: family ?? "") ?? .standing
    }

    var poseAngleClass: PoseAngleClass {
        PoseAngleClass(rawValue: angleClass ?? "") ?? .eyeLevel
    }

    /// True for motion poses or any pose with authored keyframes.
    var isDynamic: Bool {
        motion != nil || !(keyframes ?? []).isEmpty
    }

    /// Number of keyframes to animate (1 for a still pose).
    var frameCount: Int {
        max(1, keyframes?.count ?? 1)
    }
}

// MARK: - Aesthetic ideas

struct AestheticIdea: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let prompt: String
    let symbol: String
    let category: String
    /// Scene intents this idea suits (`SceneIntent.rawValue` or `"ANY"`).
    let bestFor: [String]
    /// Photo styles this idea suits (`PhotoStyle.rawValue`).
    let styles: [String]
    /// Lighting conditions that boost this idea (`LightingCondition.rawValue` or `"ANY"`).
    let lighting: [String]
    /// Dayparts: `morning`, `midday`, `goldenHour`, `night`, or `"ANY"`.
    let dayparts: [String]
    let sourceIDs: [String]
}

// MARK: - Trained Core ML model card

/// Metadata for the bundled Core ML model trained from open annotations. Displayed
/// in Aesthetic Studio so users can inspect exactly what the network is and how it
/// was evaluated.
struct TrainedModelInfo: Codable, Sendable, Equatable {
    let id: String
    let version: String
    let task: String
    let architecture: String
    let input: String
    let output: String
    let dataset: String
    let license: String
    let modelFile: String
    let trainedAt: String
    let inputDim: Int
    let contextDim: Int
    let poseDim: Int
    let trainSamples: Int
    let valSamples: Int
    let valAUC: Double
    let valAccuracy: Double
}

// MARK: - Knowledge base

/// The bundled, versioned "photographer training data" for FrameMind.
///
/// It is a curated knowledge base compiled from real photographer education and
/// aggregate statistics of open photo datasets (Unsplash Lite, MIT-Adobe FiveK, AVA).
/// Every style prior, look, pose and idea points at source IDs documented in
/// `DATA_PROVENANCE.md` and shown in the app's Aesthetic Studio.
///
/// The JSON knowledge base is a curated, transparent layer: it is **not** a neural
/// network. FrameMind additionally ships a small trained Core ML pose ranker
/// (`PoseContextRanker.mlmodel`) trained from COCO 2017 annotations; `trainedModel`
/// carries its model card. Both local layers are combined with the user's own
/// on-device feedback (see `LearnedProfile`) at runtime.
struct PhotographerKnowledgeBase: Codable, Sendable, Equatable {
    let version: String
    let title: String
    let compiled: String
    let notes: String
    let sources: [KnowledgeSource]
    let datasetEvidence: [DatasetEvidence]
    /// `SceneIntent.rawValue -> [PhotoStyle.rawValue: baseScore]`.
    let intentStyleWeights: [String: [String: Double]]
    let stylePriors: [StylePrior]
    let looks: [LookPreset]
    let poses: [PosePreset]
    let aestheticIdeas: [AestheticIdea]
    /// Model card for the bundled Core ML pose ranker (nil if the build stripped it).
    let trainedModel: TrainedModelInfo?

    static let bundled: PhotographerKnowledgeBase = loadBundled()

    static let empty = PhotographerKnowledgeBase(
        version: "0",
        title: "FrameMind",
        compiled: "",
        notes: "",
        sources: [],
        datasetEvidence: [],
        intentStyleWeights: [:],
        stylePriors: [],
        looks: [],
        poses: [],
        aestheticIdeas: [],
        trainedModel: nil
    )

    // MARK: Lookups

    func source(id: String) -> KnowledgeSource? {
        sources.first { $0.id == id }
    }

    func stylePrior(for style: PhotoStyle) -> StylePrior? {
        stylePriors.first { $0.style == style.rawValue }
    }

    func weight(for style: PhotoStyle, intent: SceneIntent) -> Double? {
        intentStyleWeights[intent.rawValue]?[style.rawValue]
    }

    func look(id: String) -> LookPreset? {
        looks.first { $0.id == id }
    }

    func lookForStyle(_ style: PhotoStyle) -> LookPreset? {
        if let lookID = stylePrior(for: style)?.lookID, let look = look(id: lookID) {
            return look
        }
        return looks.first { $0.style == style.rawValue }
    }

    func pose(id: String) -> PosePreset? {
        poses.first { $0.id == id }
    }

    func idea(id: String) -> AestheticIdea? {
        aestheticIdeas.first { $0.id == id }
    }

    func sourceTitles(for ids: [String]) -> [String] {
        ids.compactMap { source(id: $0)?.title }
    }

    var hasBundledData: Bool {
        !sources.isEmpty && !looks.isEmpty && !poses.isEmpty && !aestheticIdeas.isEmpty
    }

    // MARK: Loading

    static func load(from url: URL) throws -> PhotographerKnowledgeBase {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(PhotographerKnowledgeBase.self, from: data)
    }

    static func decode(_ data: Data) throws -> PhotographerKnowledgeBase {
        try JSONDecoder().decode(PhotographerKnowledgeBase.self, from: data)
    }

    private static func loadBundled() -> PhotographerKnowledgeBase {
        let url = Bundle.main.url(forResource: "photographer_knowledge", withExtension: "json")
            ?? Bundle.main.url(forResource: "photographer_knowledge", withExtension: "json", subdirectory: "Knowledge")
            ?? Bundle.main.url(forResource: "photographer_knowledge", withExtension: "json", subdirectory: "Resources/Knowledge")
        guard let url,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PhotographerKnowledgeBase.self, from: data) else {
            return .empty
        }
        return decoded
    }
}
