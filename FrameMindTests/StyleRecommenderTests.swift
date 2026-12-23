import XCTest
@testable import FrameMind

final class StyleRecommenderTests: XCTestCase {
    private func capture(
        scene: SceneIntent,
        style: PhotoStyle,
        feedback: Int,
        zoom: Double = 1.2,
        ev: Double = 0.1,
        score: Double = 0.8,
        seconds: TimeInterval
    ) -> PreferenceSample {
        PreferenceSample(
            scene: scene,
            style: style,
            source: .capture,
            feedback: feedback,
            zoom: zoom,
            exposureBias: ev,
            compositionScore: score,
            createdAt: Date(timeIntervalSince1970: seconds)
        )
    }

    private func stylePick(
        scene: SceneIntent,
        style: PhotoStyle,
        seconds: TimeInterval
    ) -> PreferenceSample {
        PreferenceSample(
            scene: scene,
            style: style,
            source: .stylePick,
            feedback: 1,
            zoom: 1.1,
            exposureBias: 0.1,
            compositionScore: 0,
            createdAt: Date(timeIntervalSince1970: seconds)
        )
    }

    func testEmptyProfileReturnsCuratedRankingForHalfPortrait() {
        let suggestions = StyleRecommender.suggestions(for: .portraitHalf, profile: .empty, limit: 3)
        XCTAssertEqual(suggestions.map(\.style), [.cinematicHalfBody, .softMinimal, .candid])
        XCTAssertEqual(suggestions.first?.score ?? 0, 0.98, accuracy: 0.0001)
        XCTAssertFalse(suggestions.contains { $0.isLearnedFavorite })
    }

    func testEmptyProfileCuratedRankingForOtherScenes() {
        let closeup = StyleRecommender.suggestions(for: .portraitCloseup, profile: .empty)
        XCTAssertEqual(closeup.map(\.style), [.cleanHeadshot, .softMinimal, .cinematicHalfBody])

        let group = StyleRecommender.suggestions(for: .groupShot, profile: .empty)
        XCTAssertEqual(group.map(\.style), [.group, .candid, .y2kFlash])

        let general = StyleRecommender.suggestions(for: .general, profile: .empty)
        XCTAssertEqual(general.map(\.style), [.ruleOfThirds, .street, .goldenHour])

        let fullBody = StyleRecommender.suggestions(for: .portraitFull, profile: .empty)
        XCTAssertEqual(fullBody.map(\.style), [.fullBody, .street, .filmDiary])

        let lowLight = StyleRecommender.suggestions(for: .lowLight, profile: .empty)
        XCTAssertEqual(lowLight.map(\.style), [.lowLight, .moodyCinema, .y2kFlash])
    }

    func testLearnedAffinityPromotesCandidAndMarksItAsFavorite() throws {
        let samples = [
            capture(scene: .portraitHalf, style: .candid, feedback: 1, seconds: 1),
            stylePick(scene: .portraitHalf, style: .candid, seconds: 2),
            capture(scene: .portraitHalf, style: .cinematicHalfBody, feedback: -1, seconds: 3)
        ]
        let profile = LearnedProfile.compute(from: samples)

        let suggestions = StyleRecommender.suggestions(for: .portraitHalf, profile: profile, limit: 3)
        let top = try XCTUnwrap(suggestions.first)

        XCTAssertEqual(top.style, .candid)
        XCTAssertTrue(top.isLearnedFavorite)
        XCTAssertGreaterThan(top.score, 1.0)
        XCTAssertFalse(suggestions.contains { $0.style == .cinematicHalfBody && $0.isLearnedFavorite })
    }

    func testLearningForOneSceneDoesNotLeakIntoAnotherScene() {
        let samples = [
            capture(scene: .portraitHalf, style: .candid, feedback: 1, seconds: 1),
            stylePick(scene: .portraitHalf, style: .candid, seconds: 2)
        ]
        let profile = LearnedProfile.compute(from: samples)

        let otherScene = StyleRecommender.suggestions(for: .groupShot, profile: profile, limit: 3)
        XCTAssertEqual(otherScene.map(\.style), [.group, .candid, .y2kFlash])
        XCTAssertFalse(otherScene.contains { $0.isLearnedFavorite })
    }

    func testLimitControlsNumberOfSuggestions() {
        XCTAssertEqual(StyleRecommender.suggestions(for: .lowLight, profile: .empty, limit: 2).count, 2)
        XCTAssertTrue(StyleRecommender.suggestions(for: .lowLight, profile: .empty, limit: 0).isEmpty)
    }
}
