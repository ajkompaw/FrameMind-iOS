import Foundation
import SwiftData

/// Local-only record of one capture or style pick. The model stores primitive values
/// so it stays lightweight and migration-friendly.
@Model
final class PreferenceEvent {
    var id: UUID
    var createdAt: Date
    var sceneKey: String
    var styleRaw: String
    var sourceRaw: String
    /// 0 = pending, +1 = liked, -1 = disliked.
    var feedback: Int
    var zoom: Double
    var exposureBias: Double
    var iso: Double
    var shutterSeconds: Double
    var compositionScore: Double
    var lightingConditionRaw: String
    var lightingContrast: Double

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        sceneKey: String,
        styleRaw: String,
        sourceRaw: String,
        feedback: Int = 0,
        zoom: Double = 1.0,
        exposureBias: Double = 0,
        iso: Double = 0,
        shutterSeconds: Double = 0,
        compositionScore: Double = 0,
        lightingConditionRaw: String = LightingCondition.balanced.rawValue,
        lightingContrast: Double = 0
    ) {
        self.id = id
        self.createdAt = createdAt
        self.sceneKey = sceneKey
        self.styleRaw = styleRaw
        self.sourceRaw = sourceRaw
        self.feedback = feedback
        self.zoom = zoom
        self.exposureBias = exposureBias
        self.iso = iso
        self.shutterSeconds = shutterSeconds
        self.compositionScore = compositionScore
        self.lightingConditionRaw = lightingConditionRaw
        self.lightingContrast = lightingContrast
    }
}

extension PreferenceEvent {
    var sample: PreferenceSample? {
        guard let scene = SceneIntent(storageKey: sceneKey),
              let style = PhotoStyle(rawValue: styleRaw),
              let source = PreferenceSource(rawValue: sourceRaw) else {
            return nil
        }
        return PreferenceSample(
            scene: scene,
            style: style,
            source: source,
            feedback: feedback,
            zoom: zoom,
            exposureBias: exposureBias,
            compositionScore: compositionScore,
            createdAt: createdAt
        )
    }
}
