import Foundation

/// Broad pose families used for browsing, filtering and ranker priors.
enum PoseFamily: String, CaseIterable, Codable, Sendable {
    case standing
    case formal
    case street
    case seated
    case lean
    case crouch
    case motion
    case cosplay
    case closeup
    case candid
    case wideAngle
    case angle
    case mirror

    var displayName: String {
        switch self {
        case .standing: return "Standing"
        case .formal: return "Formal"
        case .street: return "Street"
        case .seated: return "Seated"
        case .lean: return "Leaning"
        case .crouch: return "Crouch"
        case .motion: return "Dynamic"
        case .cosplay: return "Cosplay"
        case .closeup: return "Close-up"
        case .candid: return "Candid"
        case .wideAngle: return "Wide-angle"
        case .angle: return "Camera angle"
        case .mirror: return "Mirror"
        }
    }

    var symbol: String {
        switch self {
        case .standing: return "figure.stand"
        case .formal: return "tshirt.fill"
        case .street: return "building.2.fill"
        case .seated: return "chair.lounge.fill"
        case .lean: return "figure.walk"
        case .crouch: return "arrow.down.right.and.arrow.up.left"
        case .motion: return "wind"
        case .cosplay: return "theatermasks.fill"
        case .closeup: return "person.crop.circle"
        case .candid: return "camera.fill"
        case .wideAngle: return "viewfinder"
        case .angle: return "arrow.down.to.line"
        case .mirror: return "person.crop.square"
        }
    }
}

/// The camera angle a pose is designed for. Displayed on the ghost overlay and on
/// pose cards so the user knows whether to drop low, shoot overhead or tilt wide.
enum PoseAngleClass: String, CaseIterable, Codable, Sendable {
    case eyeLevel
    case lowAngle
    case highAngle
    case overhead
    case dutchTilt
    case wideAngle

    var displayName: String {
        switch self {
        case .eyeLevel: return "Eye level"
        case .lowAngle: return "Low angle"
        case .highAngle: return "High angle"
        case .overhead: return "Overhead"
        case .dutchTilt: return "Dutch tilt"
        case .wideAngle: return "Wide-angle"
        }
    }

    var shortLabel: String {
        switch self {
        case .eyeLevel: return "EYE LEVEL"
        case .lowAngle: return "LOW ANGLE"
        case .highAngle: return "HIGH ANGLE"
        case .overhead: return "OVERHEAD"
        case .dutchTilt: return "DUTCH TILT"
        case .wideAngle: return "WIDE"
        }
    }

    var symbol: String {
        switch self {
        case .eyeLevel: return "minus"
        case .lowAngle: return "arrow.up.right"
        case .highAngle: return "arrow.down.right"
        case .overhead: return "arrow.down.to.line"
        case .dutchTilt: return "rotate.left"
        case .wideAngle: return "viewfinder"
        }
    }

    var coaching: String {
        switch self {
        case .eyeLevel: return "Hold the phone at the subject's eye height."
        case .lowAngle: return "Lower the phone to waist or ground height and tilt slightly up."
        case .highAngle: return "Raise the phone above eye level and angle down."
        case .overhead: return "Hold the phone flat above the subject, aimed straight down."
        case .dutchTilt: return "Rotate the phone 10-20 degrees for a diagonal horizon."
        case .wideAngle: return "Move in close with the wide lens for exaggerated perspective."
        }
    }
}

/// Browser filters for the pose library in Aesthetic Studio.
enum PoseLibraryFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case dynamic
    case formal
    case street
    case casual
    case cosplay
    case seated
    case angles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .dynamic: return "Dynamic"
        case .formal: return "Formal"
        case .street: return "Street"
        case .casual: return "Casual"
        case .cosplay: return "Cosplay"
        case .seated: return "Seated"
        case .angles: return "Angles"
        }
    }

    func matches(_ pose: PosePreset) -> Bool {
        switch self {
        case .all:
            return true
        case .dynamic:
            return pose.isDynamic
        case .formal:
            return pose.family == PoseFamily.formal.rawValue || (pose.outfits ?? []).contains("formal")
        case .street:
            return pose.family == PoseFamily.street.rawValue || (pose.outfits ?? []).contains("street")
        case .casual:
            return (pose.outfits ?? []).contains("casual")
        case .cosplay:
            return pose.family == PoseFamily.cosplay.rawValue || (pose.outfits ?? []).contains("cosplay")
        case .seated:
            return pose.family == PoseFamily.seated.rawValue
        case .angles:
            return pose.poseAngleClass != .eyeLevel
        }
    }
}
