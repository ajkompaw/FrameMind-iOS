import Foundation

/// Gravity-derived phone attitude, independent of CoreMotion so it can be unit tested.
struct MotionSnapshot: Sendable, Equatable {
    var isAvailable: Bool
    /// Positive when the right side of the phone is lower than the left.
    var rollDegrees: Double
    /// Positive when the back camera points downward (screen tilted up); negative when
    /// the back camera points upward (shooting from a low angle).
    var cameraTiltDegrees: Double
    var timestamp: TimeInterval

    static let unavailable = MotionSnapshot(
        isAvailable: false,
        rollDegrees: 0,
        cameraTiltDegrees: 0,
        timestamp: 0
    )

    init(isAvailable: Bool, rollDegrees: Double, cameraTiltDegrees: Double, timestamp: TimeInterval) {
        self.isAvailable = isAvailable
        self.rollDegrees = rollDegrees
        self.cameraTiltDegrees = cameraTiltDegrees
        self.timestamp = timestamp
    }

    /// Builds a snapshot from `CMDeviceMotion.gravity`, expressed in the device frame:
    /// +X points right, +Y points toward the top of the screen, +Z points out of the screen.
    init(gravityX: Double, gravityY: Double, gravityZ: Double, timestamp: TimeInterval) {
        let safeY = (gravityX == 0 && gravityY == 0 && gravityZ == 0) ? -1.0 : gravityY
        let roll = atan2(gravityX, -safeY) * 180.0 / .pi
        // With the phone upright, gravity is (0, -1, 0). When the screen tilts up,
        // gravity gains a negative Z component and the back camera tilts down.
        let tilt = atan2(-gravityZ, -safeY) * 180.0 / .pi
        self.init(
            isAvailable: true,
            rollDegrees: roll.isFinite ? roll : 0,
            cameraTiltDegrees: tilt.isFinite ? tilt : 0,
            timestamp: timestamp
        )
    }

    var isLevel: Bool { abs(rollDegrees) <= 2.0 }
}
