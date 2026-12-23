import CoreGraphics
import Foundation

/// A suggested photo style. Styles drive zoom, exposure bias, look selection,
/// pose ideas and coaching. Runtime rankings and EV/zoom priors come from the bundled
/// `PhotographerKnowledgeBase`; the values here are safe fallbacks.
enum PhotoStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    // Classic photographic styles
    case cleanHeadshot
    case cinematicHalfBody
    case candid
    case ruleOfThirds
    case street
    case lowLight
    case fullBody
    case group
    // Aesthetic-forward styles compiled from photographer guides + trend reports
    case goldenHour
    case softMinimal
    case filmDiary
    case moodyCinema
    case y2kFlash

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cleanHeadshot: return "Clean Headshot"
        case .cinematicHalfBody: return "Cinematic Half-Body"
        case .candid: return "Candid"
        case .ruleOfThirds: return "Rule of Thirds"
        case .street: return "Street"
        case .lowLight: return "Low-Light"
        case .fullBody: return "Full-Body"
        case .group: return "Group"
        case .goldenHour: return "Golden Hour"
        case .softMinimal: return "Soft Minimal"
        case .filmDiary: return "Film Diary"
        case .moodyCinema: return "Moody Cinema"
        case .y2kFlash: return "Y2K Flash"
        }
    }

    var tagline: String {
        switch self {
        case .cleanHeadshot: return "Tight, crisp, distraction-free"
        case .cinematicHalfBody: return "Waist-up with a little context"
        case .candid: return "Relaxed and unposed"
        case .ruleOfThirds: return "Off-center, balanced by space"
        case .street: return "Scene first, subject placed"
        case .lowLight: return "Steady, brighter, lower zoom"
        case .fullBody: return "Head to toe, room to breathe"
        case .group: return "Everyone in frame, faces sharp"
        case .goldenHour: return "Warm rim light, soft glow"
        case .softMinimal: return "Bright, airy, quiet color"
        case .filmDiary: return "Grain, faded blacks, warm nostalgia"
        case .moodyCinema: return "Deep contrast, cool shadows, amber skin"
        case .y2kFlash: return "Hard flash energy, digicam grain"
        }
    }

    var symbol: String {
        switch self {
        case .cleanHeadshot: return "person.crop.square"
        case .cinematicHalfBody: return "film"
        case .candid: return "camera.fill"
        case .ruleOfThirds: return "grid"
        case .street: return "building.2.fill"
        case .lowLight: return "moon.stars.fill"
        case .fullBody: return "figure.walk"
        case .group: return "person.3.fill"
        case .goldenHour: return "sun.haze.fill"
        case .softMinimal: return "circle.lefthalf.filled"
        case .filmDiary: return "camera.filters"
        case .moodyCinema: return "clapperboard.fill"
        case .y2kFlash: return "bolt.fill"
        }
    }

    /// Fallback preferred zoom range in *display* zoom (1.0 = wide lens). The bundled
    /// knowledge base supplies the same ranges as data.
    var zoomRange: ClosedRange<CGFloat> {
        switch self {
        case .cleanHeadshot: return 1.7...2.6
        case .cinematicHalfBody: return 1.3...1.9
        case .candid: return 1.0...1.35
        case .ruleOfThirds: return 1.0...1.3
        case .street: return 1.0...1.45
        case .lowLight: return 1.0...1.2
        case .fullBody: return 1.0...1.08
        case .group: return 1.0...1.12
        case .goldenHour: return 1.1...1.6
        case .softMinimal: return 1.2...1.8
        case .filmDiary: return 1.0...1.5
        case .moodyCinema: return 1.15...1.75
        case .y2kFlash: return 1.0...1.3
        }
    }

    /// Fallback starting exposure bias for balanced light, in EV. The knowledge base's
    /// per-lighting EV table takes over when it is loaded.
    var defaultExposureBias: Float {
        switch self {
        case .cleanHeadshot: return 0.25
        case .cinematicHalfBody: return 0.15
        case .candid: return 0.1
        case .ruleOfThirds: return 0.1
        case .street: return 0.05
        case .lowLight: return 0.15
        case .fullBody: return 0.1
        case .group: return 0.2
        case .goldenHour: return 0.15
        case .softMinimal: return 0.35
        case .filmDiary: return 0.1
        case .moodyCinema: return -0.15
        case .y2kFlash: return -0.05
        }
    }
}

extension SceneIntent {
    /// Fallback style ranking before learned preferences. Mirrors the ordering encoded
    /// in `photographer_knowledge.json`'s `intentStyleWeights` so rankings stay
    /// deterministic if the bundled resource is ever unavailable.
    var baseStyleIDs: [PhotoStyle] {
        switch self {
        case .portraitCloseup:
            return [.cleanHeadshot, .softMinimal, .cinematicHalfBody, .goldenHour, .y2kFlash, .candid, .moodyCinema, .filmDiary, .lowLight, .ruleOfThirds, .street, .fullBody, .group]
        case .portraitHalf:
            return [.cinematicHalfBody, .softMinimal, .candid, .goldenHour, .filmDiary, .ruleOfThirds, .moodyCinema, .y2kFlash, .cleanHeadshot, .lowLight, .street, .fullBody, .group]
        case .portraitFull:
            return [.fullBody, .street, .filmDiary, .candid, .ruleOfThirds, .goldenHour, .y2kFlash, .moodyCinema, .softMinimal, .cinematicHalfBody, .lowLight, .cleanHeadshot, .group]
        case .groupShot:
            return [.group, .candid, .y2kFlash, .filmDiary, .goldenHour, .ruleOfThirds, .softMinimal, .cinematicHalfBody, .fullBody, .moodyCinema, .lowLight, .street, .cleanHeadshot]
        case .lowLight:
            return [.lowLight, .moodyCinema, .y2kFlash, .filmDiary, .goldenHour, .candid, .cinematicHalfBody, .street, .ruleOfThirds, .softMinimal, .cleanHeadshot, .group, .fullBody]
        case .backlit:
            return [.goldenHour, .candid, .cinematicHalfBody, .filmDiary, .softMinimal, .ruleOfThirds, .moodyCinema, .y2kFlash, .cleanHeadshot, .lowLight, .street, .fullBody, .group]
        case .general:
            return [.ruleOfThirds, .street, .goldenHour, .filmDiary, .softMinimal, .moodyCinema, .candid, .y2kFlash, .lowLight, .cinematicHalfBody, .fullBody, .cleanHeadshot, .group]
        }
    }
}
