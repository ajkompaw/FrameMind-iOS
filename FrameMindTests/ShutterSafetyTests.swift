import XCTest
@testable import FrameMind

final class ShutterSafetyTests: XCTestCase {
    func testRiskThresholdIsOneOverThirtySeconds() {
        XCTAssertFalse(ShutterSafety.isAtRisk(1.0 / 125.0))
        XCTAssertFalse(ShutterSafety.isAtRisk(1.0 / 30.0))
        XCTAssertTrue(ShutterSafety.isAtRisk(1.0 / 15.0))
        XCTAssertTrue(ShutterSafety.isAtRisk(0.5))
        XCTAssertFalse(ShutterSafety.isAtRisk(.infinity))
    }

    func testFormatting() {
        XCTAssertEqual(ShutterSafety.formatted(1.0 / 15.0), "1/15s")
        XCTAssertEqual(ShutterSafety.formatted(1.0 / 125.0), "1/125s")
        XCTAssertEqual(ShutterSafety.formatted(1.0), "1s")
        XCTAssertEqual(ShutterSafety.formatted(0.5), "1/2s")
        XCTAssertEqual(ShutterSafety.formatted(0), "—")
    }

    func testWarningOnlyAppearsAtRisk() {
        XCTAssertNil(ShutterSafety.warning(for: 1.0 / 125.0))
        let warning = ShutterSafety.warning(for: 1.0 / 15.0)
        XCTAssertTrue(warning?.contains("Slow shutter 1/15s") ?? false)
        XCTAssertTrue(warning?.contains("add light") ?? false)
    }
}
