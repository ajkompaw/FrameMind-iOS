import CoreGraphics
import Foundation

/// Tunable hardware knobs. Exposed to the UI as display zoom (1.0 = wide lens),
/// never as the raw virtual-device zoom factor.
struct CameraHardwareState: Sendable, Equatable {
    var position: CameraPosition = .back
    var cameraName: String = "Camera"
    var zoom: CGFloat = 1.0
    var minZoom: CGFloat = 1.0
    var maxZoom: CGFloat = 5.0
    var exposureBias: Float = 0
    var minExposureBias: Float = -2
    var maxExposureBias: Float = 2
    var iso: Float = 100
    var shutterDuration: Double = 1.0 / 60.0
    var minISO: Float = 50
    var maxISO: Float = 3200
    var minShutterDuration: Double = 1.0 / 8000.0
    var maxShutterDuration: Double = 1.0
    var lensPosition: Float = 0.5
    var whiteBalanceTemperature: Float = 5200
    var manualExposureEnabled: Bool = false
    var manualFocusEnabled: Bool = false
    var manualWhiteBalanceEnabled: Bool = false
    var supportsProRAW: Bool = false
    var displayZoomMultiplier: CGFloat = 1.0

    static let placeholder = CameraHardwareState()
}

enum CameraPosition: String, Sendable, Equatable {
    case back
    case front

    var displayName: String {
        self == .back ? "Back Camera" : "Front Camera"
    }
}

enum CaptureFormat: String, CaseIterable, Identifiable, Sendable {
    case heif
    case jpeg
    case proRAW

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .heif: return "HEIF"
        case .jpeg: return "JPEG"
        case .proRAW: return "ProRAW"
        }
    }

    var fileExtension: String {
        switch self {
        case .heif: return "heic"
        case .jpeg: return "jpg"
        case .proRAW: return "dng"
        }
    }
}

struct OverlayOptions: Sendable, Equatable {
    var showGrid: Bool = false
    var showHorizon: Bool = true
    /// Live skeleton tracked on the primary subject.
    var showPoseGuide: Bool = false
    /// Ghost skeleton of the suggested/selected pose plan.
    var showPosePlanGuide: Bool = true
    var showReticle: Bool = true
    /// Leading lines, vanishing point, symmetry axis and natural-frame guides.
    var showCompositionGuide: Bool = true
    /// Eye markers and the suggested look target.
    var showGazeGuide: Bool = true
    /// Sun / key-light marker and shadow direction.
    var showSunGuide: Bool = true
}

enum LockedParameter: String, CaseIterable, Identifiable, Sendable {
    case zoom
    case exposure
    case focus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zoom: return "Zoom"
        case .exposure: return "Exposure"
        case .focus: return "Focus"
        }
    }

    var symbol: String {
        switch self {
        case .zoom: return "plus.magnifyingglass"
        case .exposure: return "sun.max.fill"
        case .focus: return "scope"
        }
    }
}

/// When a parameter is locked, AI Auto-Tune leaves it alone and the user controls it
/// from the Pro sheet or by pinching the viewfinder.
struct AutoTuneLocks: Sendable, Equatable {
    var zoom: Bool = false
    var exposure: Bool = false
    var focus: Bool = false

    var anyLocked: Bool { zoom || exposure || focus }

    func isLocked(_ parameter: LockedParameter) -> Bool {
        switch parameter {
        case .zoom: return zoom
        case .exposure: return exposure
        case .focus: return focus
        }
    }

    mutating func toggle(_ parameter: LockedParameter) {
        switch parameter {
        case .zoom: zoom.toggle()
        case .exposure: exposure.toggle()
        case .focus: focus.toggle()
        }
    }
}

enum CameraStatus: Equatable, Sendable {
    case idle
    case requestingPermission
    case preparing
    case running
    case denied
    case restricted
    case failed(String)

    /// The live preview should exist while the session configures and runs, so the
    /// preview layer can attach before `startRunning()`.
    var showsPreview: Bool {
        self == .preparing || self == .running
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

// MARK: - Transient UI feedback

struct PendingFeedback: Identifiable, Equatable {
    let id: UUID
    let style: PhotoStyle
    /// Name of the bundled look that was baked into the saved photo, if grading ran.
    let lookName: String?

    init(eventID: UUID, style: PhotoStyle, lookName: String? = nil) {
        self.id = eventID
        self.style = style
        self.lookName = lookName
    }
}

enum ToastStyle: Equatable, Sendable {
    case success
    case info
    case error
}

struct ToastMessage: Identifiable, Equatable {
    let id: UUID
    let text: String
    let style: ToastStyle

    init(text: String, style: ToastStyle) {
        self.id = UUID()
        self.text = text
        self.style = style
    }
}
