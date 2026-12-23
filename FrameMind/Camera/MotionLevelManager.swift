import CoreMotion
import Foundation
import Observation
import QuartzCore

/// Publishes gravity-derived roll and camera tilt at ~20 Hz for the live horizon line
/// and angle coaching. CMMotionManager callbacks arrive on the main operation queue;
/// the parsed, Sendable snapshot is hopped onto the main actor.
@MainActor
@Observable
final class MotionLevelManager {
    private(set) var snapshot: MotionSnapshot = .unavailable

    @ObservationIgnored private let motionManager = CMMotionManager()
    @ObservationIgnored private var isRunning = false

    init() {}

    func start() {
        guard !isRunning, motionManager.isDeviceMotionAvailable else { return }
        isRunning = true
        motionManager.deviceMotionUpdateInterval = 1.0 / 20.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let gravity = motion.gravity
            let next = MotionSnapshot(
                gravityX: Double(gravity.x),
                gravityY: Double(gravity.y),
                gravityZ: Double(gravity.z),
                timestamp: CACurrentMediaTime()
            )
            Task { @MainActor [weak self] in
                self?.snapshot = next
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        motionManager.stopDeviceMotionUpdates()
        snapshot = .unavailable
    }
}
