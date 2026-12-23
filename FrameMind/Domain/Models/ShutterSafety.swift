import Foundation

/// Formats shutter speeds and decides when handheld motion blur becomes a real risk.
enum ShutterSafety {
    /// Anything slower than 1/30 s is flagged for hand-held people photography.
    static let riskThreshold: TimeInterval = 1.0 / 30.0

    static func isAtRisk(_ duration: TimeInterval) -> Bool {
        duration.isFinite && duration > riskThreshold + 0.0005
    }

    static func formatted(_ duration: TimeInterval) -> String {
        guard duration.isFinite, duration > 0 else { return "—" }
        if duration >= 0.95 {
            if abs(duration - 1.0) < 0.05 { return "1s" }
            return String(format: "%.1fs", duration)
        }
        let denominator = max(1, Int((1.0 / duration).rounded()))
        return "1/\(denominator)s"
    }

    static func warning(for duration: TimeInterval) -> String? {
        guard isAtRisk(duration) else { return nil }
        return "Slow shutter \(formatted(duration)) — brace your phone or add light."
    }
}
