import CoreGraphics
import Foundation

/// A suggested photo style. Styles drive zoom, exposure bias and coaching.
enum PhotoStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case cleanHeadshot
    case cinematicHalfBody
    case candid
    case ruleOfThirds
    case street
    case lowLight
    case fullBody
    case group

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
        }
    }

    /// Preferred zoom range, expressed in *display* zoom (1.0 = the wide lens).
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
        }
    }

    /// Starting exposure bias when the light is already balanced, in EV.
    var defaultExposureBias: Float {
        switch self {
        case .cleanHeadshot: return 0.2
        case .cinematicHalfBody: return 0.15
        case .candid: return 0.1
        case .ruleOfThirds: return 0.1
        case .street: return 0.05
        case .lowLight: return 0.15
        case .fullBody: return 0.15
        case .group: return 0.2
        }
    }
}

extension SceneIntent {
    /// Base style rankings before any learned preference is applied.
    var baseStyleIDs: [PhotoStyle] {
        switch self {
        case .portraitCloseup:
            return [.cleanHeadshot, .cinematicHalfBody, .candid]
        case .portraitHalf:
            return [.cinematicHalfBody, .candid, .ruleOfThirds]
        case .portraitFull:
            return [.fullBody, .ruleOfThirds, .candid]
        case .groupShot:
            return [.group, .candid, .ruleOfThirds]
        case .lowLight:
            return [.lowLight, .cinematicHalfBody, .candid]
        case .backlit:
            return [.candid, .cinematicHalfBody, .ruleOfThirds]
        case .general:
            return [.ruleOfThirds, .street, .candid]
        }
    }
}
