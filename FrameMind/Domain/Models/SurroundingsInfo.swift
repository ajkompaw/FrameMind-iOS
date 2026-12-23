import CoreGraphics
import Foundation

// MARK: - Surroundings (Vision image classification)

/// Coarse environment buckets shared with the Python training pipeline
/// (`Training/features.py`). Order matters: it is the one-hot order of the model's
/// context vector.
enum EnvironmentKind: String, CaseIterable, Codable, Sendable {
    case nature
    case urban
    case beach
    case cafe
    case indoor
    case night
    case stage
    case plain
    case unknown

    var displayName: String {
        switch self {
        case .nature: return "Nature"
        case .urban: return "Urban"
        case .beach: return "Beach / water"
        case .cafe: return "Cafe / restaurant"
        case .indoor: return "Indoor"
        case .night: return "Night"
        case .stage: return "Stage / event"
        case .plain: return "Studio / plain"
        case .unknown: return "Scanning"
        }
    }

    var symbol: String {
        switch self {
        case .nature: return "leaf.fill"
        case .urban: return "building.2.fill"
        case .beach: return "beach.umbrella.fill"
        case .cafe: return "cup.and.saucer.fill"
        case .indoor: return "house.fill"
        case .night: return "moon.stars.fill"
        case .stage: return "theatermasks.fill"
        case .plain: return "rectangle.dashed"
        case .unknown: return "sparkle.magnifyingglass"
        }
    }
}

/// Outfit families the pose ranker and coaching cues can react to. Derived from
/// on-device Vision classification labels — no network call, no upload.
enum OutfitClass: String, CaseIterable, Codable, Sendable {
    case formal
    case casual
    case street
    case cosplay
    case athletic
    case outerwear
    case unknown

    var displayName: String {
        switch self {
        case .formal: return "Formal"
        case .casual: return "Casual"
        case .street: return "Streetwear"
        case .cosplay: return "Cosplay / costume"
        case .athletic: return "Athletic"
        case .outerwear: return "Outerwear"
        case .unknown: return "Any outfit"
        }
    }

    var symbol: String {
        switch self {
        case .formal: return "tshirt.fill"
        case .casual: return "figure.stand"
        case .street: return "shoe.fill"
        case .cosplay: return "theatermasks.fill"
        case .athletic: return "figure.run"
        case .outerwear: return "cloud.snow.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

struct SceneLabel: Sendable, Equatable {
    let identifier: String
    let confidence: Float
}

struct OutfitGuess: Sendable, Equatable, Identifiable {
    let kind: OutfitClass
    let confidence: Double
    let evidence: [String]

    var id: String { kind.rawValue }
}

/// What the app currently reads about the place and the subject's clothing.
struct SurroundingsInfo: Sendable, Equatable {
    let environment: EnvironmentKind
    let environmentConfidence: Double
    let labels: [SceneLabel]
    let outfits: [OutfitGuess]

    var dominantOutfit: OutfitGuess? { outfits.first }
    var outfit: OutfitClass { outfits.first?.kind ?? .unknown }
    var topLabels: [SceneLabel] { Array(labels.prefix(4)) }

    static let empty = SurroundingsInfo(
        environment: .unknown,
        environmentConfidence: 0,
        labels: [],
        outfits: []
    )
}

// MARK: - Composition analysis (luma grid + Hough lines)

/// The side of the frame with room for the subject to look or move into.
enum OpenSide: String, Sendable, CaseIterable {
    case left
    case right
    case center

    var displayName: String {
        switch self {
        case .left: return "left"
        case .right: return "right"
        case .center: return "center"
        }
    }
}

/// A straight edge detected on the luma grid, in Vision-normalized coordinates
/// (bottom-left origin). `strength` is the normalized edge support (0...1).
struct LeadingLine: Sendable, Equatable, Identifiable {
    let id: Int
    let start: CGPoint
    let end: CGPoint
    let strength: Double

    var length: Double {
        let dx = Double(end.x - start.x)
        let dy = Double(end.y - start.y)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Angle in degrees, folded into 0...90.
    var angleDegrees: Double {
        let dx = abs(Double(end.x - start.x))
        let dy = abs(Double(end.y - start.y))
        guard dx > 0.0001 || dy > 0.0001 else { return 0 }
        let degrees = atan2(dy, dx) * 180.0 / .pi
        return degrees > 90 ? 180 - degrees : degrees
    }
}

/// Geometry read from the brightness grid and used by overlays, pose selection and
/// the context vector sent to the Core ML pose ranker.
struct CompositionInfo: Sendable, Equatable {
    let leadingLines: [LeadingLine]
    /// Intersection of the strongest converging leading lines, Vision-normalized.
    let vanishingPoint: CGPoint?
    let symmetryScore: Double
    let symmetryAxisX: Double?
    let hasNaturalFrame: Bool
    let openSide: OpenSide
    /// Brightest smoothed luma cell — a useful "look toward the light" target.
    let brightestPoint: CGPoint
    /// Fraction of frame cells that fall well below the frame's mean luma (deep
    /// shadows / cast-shadow areas).
    let shadowCoverage: Double
    /// Side of the frame whose lower half is darker (where cast shadows fall).
    let detectedShadowSide: OpenSide
    let brightestSide: OpenSide
    let subjectOnThird: Bool
    let score: Double
    let summary: String

    var hasLeadingLines: Bool { !leadingLines.isEmpty }

    static let neutral = CompositionInfo(
        leadingLines: [],
        vanishingPoint: nil,
        symmetryScore: 0,
        symmetryAxisX: nil,
        hasNaturalFrame: false,
        openSide: .center,
        brightestPoint: CGPoint(x: 0.5, y: 0.65),
        shadowCoverage: 0,
        detectedShadowSide: .center,
        brightestSide: .center,
        subjectOnThird: false,
        score: 0.55,
        summary: "Reading composition…"
    )
}

// MARK: - Eyes & gaze

/// Eye centers, pupils and a coarse openness reading derived from Vision face
/// landmarks. Coordinates are Vision-normalized (bottom-left origin, unmirrored).
struct FaceEyes: Sendable, Equatable {
    let leftCenter: CGPoint
    let rightCenter: CGPoint
    let leftPupil: CGPoint?
    let rightPupil: CGPoint?
    /// 0 (closed) ... 1 (wide open), from eye-contour aspect ratio.
    let openness: Double
    /// -1 (looking image-left) ... +1 (looking image-right).
    let gazeX: Double
    /// -1 (looking down) ... +1 (looking up), in image coordinates.
    let gazeY: Double
    let isClosed: Bool

    var midpoint: CGPoint {
        CGPoint(
            x: (leftCenter.x + rightCenter.x) / 2,
            y: (leftCenter.y + rightCenter.y) / 2
        )
    }

    /// Eye-line direction in image coordinates (y up), unit length when available.
    var gazeVector: CGPoint {
        let vx = gazeX
        let vy = gazeY
        let length = (vx * vx + vy * vy).squareRoot()
        guard length > 0.08 else { return .zero }
        return CGPoint(x: vx / length, y: vy / length)
    }
}

enum GazeTargetKind: String, Sendable {
    case lens
    case light
    case leadingLine
    case openSpace
    case upward
    case action
    case mirror

    var symbol: String {
        switch self {
        case .lens: return "camera.aperture"
        case .light: return "sun.max.fill"
        case .leadingLine: return "arrow.up.right"
        case .openSpace: return "arrow.left.and.right"
        case .upward: return "arrow.up"
        case .action: return "sparkles"
        case .mirror: return "person.crop.square"
        }
    }
}

/// Where the subject should look for the current frame, with a concrete on-screen
/// point for the overlay and a short coaching line.
struct GazeTarget: Sendable, Equatable {
    let kind: GazeTargetKind
    /// Target in Vision-normalized coordinates (bottom-left origin).
    let point: CGPoint
    let title: String
    let instruction: String
    let reason: String
    let confidence: Double
}

/// Live eye + look-target read for the primary face.
struct GazeInsight: Sendable, Equatable {
    let target: GazeTarget
    let eyes: FaceEyes?
    let eyeCount: Int
    let isBlinking: Bool
    let isOnTarget: Bool
    /// One-line cue suitable for the coach pill or a HUD chip.
    let cue: String
}
