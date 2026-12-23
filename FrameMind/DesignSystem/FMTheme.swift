import Foundation
import SwiftUI
import UIKit

/// FrameMind's dark, minimal visual language: near-black ink, soft white type, a
/// signal-lime accent for AI actions and a small warm/cool palette for coaching.
enum FMTheme {
    static var ink: Color { Color(red: 0.035, green: 0.043, blue: 0.039) }
    static var inkElevated: Color { Color(red: 0.070, green: 0.084, blue: 0.076) }
    static var surface: Color { Color(red: 0.090, green: 0.106, blue: 0.097) }
    static var surfaceRaised: Color { Color(red: 0.126, green: 0.148, blue: 0.136) }

    static var accent: Color { Color(red: 0.851, green: 1.0, blue: 0.341) }
    static var accentPressed: Color { Color(red: 0.706, green: 0.902, blue: 0.239) }
    static var amber: Color { Color(red: 1.0, green: 0.714, blue: 0.361) }
    static var sky: Color { Color(red: 0.525, green: 0.843, blue: 0.984) }
    static var rose: Color { Color(red: 1.0, green: 0.624, blue: 0.722) }

    static var textSecondary: Color { Color.white.opacity(0.64) }
    static var textTertiary: Color { Color.white.opacity(0.42) }
    static var hairline: Color { Color.white.opacity(0.10) }
    static var cardFill: Color { Color.white.opacity(0.055) }

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

extension Color {
    /// Builds a color from a `#RRGGBB` string (used by bundled look swatches).
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else {
            self = .white
            return
        }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}

extension CoachCategory {
    var tint: Color {
        switch self {
        case .lighting: return FMTheme.amber
        case .angle: return FMTheme.sky
        case .framing: return FMTheme.accent
        case .pose: return FMTheme.rose
        case .gaze: return FMTheme.sky
        }
    }
}

/// Haptics are fire-and-forget and must be triggered from the main actor.
@MainActor
enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func shutter() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
