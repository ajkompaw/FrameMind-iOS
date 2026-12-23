import XCTest
@testable import FrameMind

final class AestheticAdvisorTests: XCTestCase {
    func testWindowLightIdeaWinsForSoftMinimalHalfPortraitAtMidday() {
        let input = AestheticInput(intent: .portraitHalf, style: .softMinimal, lighting: .balanced, hour: 14)
        let ideas = AestheticAdvisor.suggestions(for: input, limit: 4)

        XCTAssertEqual(ideas.first?.id, "window_soft")
        XCTAssertEqual(ideas.count, 4)
    }

    func testFlashIdeasSurfaceForY2KLowLightAtNight() {
        let input = AestheticInput(intent: .lowLight, style: .y2kFlash, lighting: .lowLight, hour: 22)
        let ideas = AestheticAdvisor.suggestions(for: input, limit: 6)
        let ids = ideas.map(\.id)

        XCTAssertEqual(ideas.first?.id, "direct_flash")
        XCTAssertTrue(ids.contains("digicam_close"))
        XCTAssertTrue(ids.contains("mirror_selfie"))
    }

    func testDaypartBuckets() {
        XCTAssertEqual(Daypart.from(hour: 7), .morning)
        XCTAssertEqual(Daypart.from(hour: 10), .morning)
        XCTAssertEqual(Daypart.from(hour: 11), .midday)
        XCTAssertEqual(Daypart.from(hour: 15), .midday)
        XCTAssertEqual(Daypart.from(hour: 16), .goldenHour)
        XCTAssertEqual(Daypart.from(hour: 19), .goldenHour)
        XCTAssertEqual(Daypart.from(hour: 20), .night)
        XCTAssertEqual(Daypart.from(hour: 2), .night)
        XCTAssertEqual(Daypart.from(hour: 25), .night)
    }

    func testSuggestionsAreSortedByScoreAndLimited() {
        let input = AestheticInput(intent: .portraitHalf, style: .cinematicHalfBody, lighting: .backlit, hour: 18)
        let ideas = AestheticAdvisor.suggestions(for: input, limit: 16)
        let scores = ideas.map { AestheticAdvisor.score($0, for: input) }

        XCTAssertEqual(scores, scores.sorted(by: >))
        XCTAssertEqual(AestheticAdvisor.suggestions(for: input, limit: 2).count, 2)
        XCTAssertTrue(AestheticAdvisor.suggestions(for: input, limit: 0).isEmpty)
    }
}

final class PoseAdvisorTests: XCTestCase {
    func testSoftMinimalHalfPortraitSuggestsTriangle() {
        let top = PoseAdvisor.topSuggestion(for: .portraitHalf, style: .softMinimal, knowledge: .bundled)
        XCTAssertEqual(top?.id, "triangle")
    }

    func testStreetFullBodySuggestsWalking() {
        let top = PoseAdvisor.topSuggestion(for: .portraitFull, style: .street, knowledge: .bundled)
        XCTAssertEqual(top?.id, "walking")
    }

    func testLowLightSceneSuggestsCafeCandidFirst() {
        let top = PoseAdvisor.topSuggestion(for: .lowLight, style: .lowLight, knowledge: .bundled)
        XCTAssertEqual(top?.id, "cafeCandid")
        XCTAssertEqual(PoseAdvisor.suggestions(for: .lowLight, style: .lowLight, knowledge: .bundled, limit: 3).count, 3)
    }

    func testEverySceneHasPoseIdeas() {
        for intent in SceneIntent.allCases {
            let ideas = PoseAdvisor.suggestions(for: intent, style: .candid, knowledge: .bundled, limit: 4)
            XCTAssertFalse(ideas.isEmpty, "No pose ideas for \(intent.rawValue)")
        }
    }
}
