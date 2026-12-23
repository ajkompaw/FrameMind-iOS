import Foundation

/// High-level scene read produced every analyzed frame.
enum SceneIntent: String, Codable, CaseIterable, Identifiable, Sendable {
    case portraitCloseup = "PORTRAIT_CLOSEUP"
    case portraitHalf = "PORTRAIT_HALF"
    case portraitFull = "PORTRAIT_FULL"
    case groupShot = "GROUP_SHOT"
    case lowLight = "LOW_LIGHT_SCENE"
    case backlit = "BACKLIT_SUBJECT"
    case general = "GENERAL"

    var id: String { rawValue }

    /// Stable key used by the SwiftData learning store.
    var storageKey: String {
        switch self {
        case .portraitCloseup: return "portrait_closeup"
        case .portraitHalf: return "portrait_half"
        case .portraitFull: return "portrait_full"
        case .groupShot: return "group_shot"
        case .lowLight: return "low_light"
        case .backlit: return "backlit"
        case .general: return "general"
        }
    }

    init?(storageKey: String) {
        switch storageKey {
        case "portrait_closeup": self = .portraitCloseup
        case "portrait_half": self = .portraitHalf
        case "portrait_full": self = .portraitFull
        case "group_shot": self = .groupShot
        case "low_light": self = .lowLight
        case "backlit": self = .backlit
        case "general": self = .general
        default: return nil
        }
    }

    var displayName: String {
        switch self {
        case .portraitCloseup: return "Portrait · Close-up"
        case .portraitHalf: return "Portrait · Half"
        case .portraitFull: return "Portrait · Full"
        case .groupShot: return "Group"
        case .lowLight: return "Low light"
        case .backlit: return "Backlit"
        case .general: return "Open scene"
        }
    }

    var symbol: String {
        switch self {
        case .portraitCloseup: return "person.crop.circle"
        case .portraitHalf: return "person.crop.rectangle"
        case .portraitFull: return "figure.stand"
        case .groupShot: return "person.3.fill"
        case .lowLight: return "moon.stars.fill"
        case .backlit: return "sun.haze.fill"
        case .general: return "viewfinder"
        }
    }

    /// Like the example: "Looks like a portrait → Try:"
    var suggestionLead: String {
        switch self {
        case .portraitCloseup: return "Looks like a close-up → Try:"
        case .portraitHalf: return "Looks like a portrait → Try:"
        case .portraitFull: return "Full-body moment → Try:"
        case .groupShot: return "Group moment → Try:"
        case .lowLight: return "Low light scene → Try:"
        case .backlit: return "Subject is backlit → Try:"
        case .general: return "Open scene → Try:"
        }
    }

    var isPersonCentric: Bool {
        switch self {
        case .portraitCloseup, .portraitHalf, .portraitFull, .groupShot, .backlit:
            return true
        case .lowLight, .general:
            return false
        }
    }
}
