import SwiftData
import XCTest
@testable import FrameMind

final class PreferenceRepositoryTests: XCTestCase {
    @MainActor
    private func makeRepository() throws -> PreferenceRepository {
        let schema = Schema([PreferenceEvent.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return PreferenceRepository(container: container)
    }

    @MainActor
    func testLikedAndDislikedCapturesBuildScenePreference() async throws {
        let repository = try makeRepository()

        let first = repository.recordCapture(
            scene: .portraitHalf,
            style: .cinematicHalfBody,
            zoom: 1.5,
            exposureBias: 0.3,
            iso: 200,
            shutterSeconds: 1.0 / 100.0,
            compositionScore: 0.82,
            lighting: TestFixtures.lighting()
        )
        repository.setFeedback(for: first, liked: true)

        let second = repository.recordCapture(
            scene: .portraitHalf,
            style: .cinematicHalfBody,
            zoom: 1.55,
            exposureBias: 0.35,
            iso: 200,
            shutterSeconds: 1.0 / 100.0,
            compositionScore: 0.78,
            lighting: TestFixtures.lighting()
        )
        repository.setFeedback(for: second, liked: true)

        let third = repository.recordCapture(
            scene: .portraitHalf,
            style: .candid,
            zoom: 1.1,
            exposureBias: 0.0,
            iso: 400,
            shutterSeconds: 1.0 / 60.0,
            compositionScore: 0.5,
            lighting: TestFixtures.lighting()
        )
        repository.setFeedback(for: third, liked: false)

        let profile = repository.profile
        XCTAssertFalse(profile.isEmpty)
        XCTAssertEqual(profile.totalEvents, 3)
        XCTAssertEqual(profile.totalCaptures, 3)
        XCTAssertEqual(profile.totalRatedCaptures, 3)
        XCTAssertEqual(profile.totalLiked, 2)
        XCTAssertEqual(profile.overallLikeRate ?? 0, 2.0 / 3.0, accuracy: 0.0001)

        let preference = try XCTUnwrap(profile.preference(for: .portraitHalf))
        XCTAssertEqual(preference.captureCount, 3)
        XCTAssertEqual(preference.likedCount, 2)
        XCTAssertEqual(preference.dislikedCount, 1)
        XCTAssertEqual(preference.likeRate ?? 0, 2.0 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(preference.preferredStyle, .cinematicHalfBody)
        XCTAssertEqual(preference.preferredExposureBias ?? 0, 0.325, accuracy: 0.002)
        XCTAssertEqual(preference.preferredZoom ?? 0, 1.525, accuracy: 0.002)
        XCTAssertEqual(preference.averageCompositionScore ?? 0, 0.7, accuracy: 0.002)
        XCTAssertEqual(preference.affinity(for: .cinematicHalfBody), 1.0, accuracy: 0.001)
        XCTAssertLessThan(preference.affinity(for: .candid), 0)
    }

    @MainActor
    func testStylePickIsRecordedAsWeakAcceptance() async throws {
        let repository = try makeRepository()
        repository.recordStylePick(
            scene: .groupShot,
            style: .candid,
            zoom: 1.0,
            exposureBias: 0.1
        )

        XCTAssertEqual(repository.profile.totalStylePicks, 1)
        XCTAssertEqual(repository.profile.totalEvents, 1)

        let preference = try XCTUnwrap(repository.profile.preference(for: .groupShot))
        XCTAssertEqual(preference.eventCount, 1)
        XCTAssertEqual(preference.captureCount, 0)
        XCTAssertEqual(preference.stylePickCount, 1)
        XCTAssertEqual(preference.preferredStyle, .candid)
        XCTAssertNil(preference.preferredExposureBias)
        XCTAssertNil(preference.preferredZoom)
        XCTAssertNil(preference.likeRate)
        XCTAssertEqual(preference.affinity(for: .candid), 0.6, accuracy: 0.001)
    }

    @MainActor
    func testPendingCaptureIsStoredButNotRated() async throws {
        let repository = try makeRepository()
        let lowLight = TestFixtures.lighting(
            condition: .lowLight,
            mean: 0.16,
            subject: 0.15,
            isLowLight: true,
            suggestedBias: 0.55
        )

        let id = repository.recordCapture(
            scene: .lowLight,
            style: .lowLight,
            zoom: 1.0,
            exposureBias: 0.6,
            iso: 800,
            shutterSeconds: 1.0 / 30.0,
            compositionScore: 0.6,
            lighting: lowLight
        )

        let preference = try XCTUnwrap(repository.profile.preference(for: .lowLight))
        XCTAssertEqual(preference.captureCount, 1)
        XCTAssertEqual(preference.likedCount, 0)
        XCTAssertEqual(preference.dislikedCount, 0)
        XCTAssertNil(preference.likeRate)
        XCTAssertNil(repository.profile.overallLikeRate)
        XCTAssertEqual(repository.profile.totalRatedCaptures, 0)
        XCTAssertEqual(preference.preferredStyle, .lowLight)
        XCTAssertEqual(preference.preferredExposureBias ?? 0, 0.6, accuracy: 0.001)
        XCTAssertEqual(preference.preferredZoom ?? 0, 1.0, accuracy: 0.001)

        repository.setFeedback(for: id, liked: true)
        XCTAssertEqual(repository.profile.totalLiked, 1)
        XCTAssertEqual(repository.profile.totalRatedCaptures, 1)
        XCTAssertEqual(repository.profile.overallLikeRate ?? 0, 1.0, accuracy: 0.001)
    }

    @MainActor
    func testResetAllClearsStoredEventsAndAllowsNewOnes() async throws {
        let repository = try makeRepository()

        let id = repository.recordCapture(
            scene: .portraitHalf,
            style: .cinematicHalfBody,
            zoom: 1.4,
            exposureBias: 0.2,
            iso: 160,
            shutterSeconds: 1.0 / 125.0,
            compositionScore: 0.8,
            lighting: TestFixtures.lighting()
        )
        repository.setFeedback(for: id, liked: true)
        repository.recordStylePick(scene: .backlit, style: .candid, zoom: 1.1, exposureBias: 0.4)
        XCTAssertFalse(repository.profile.isEmpty)

        repository.resetAll()

        XCTAssertTrue(repository.profile.isEmpty)
        XCTAssertEqual(repository.profile.totalEvents, 0)
        XCTAssertTrue(repository.profile.scenes.isEmpty)
        XCTAssertNil(repository.profile.overallLikeRate)

        let newID = repository.recordCapture(
            scene: .portraitHalf,
            style: .candid,
            zoom: 1.2,
            exposureBias: 0.1,
            iso: 200,
            shutterSeconds: 1.0 / 125.0,
            compositionScore: 0.6,
            lighting: TestFixtures.lighting()
        )
        repository.setFeedback(for: newID, liked: false)

        XCTAssertEqual(repository.profile.totalEvents, 1)
        let preference = try XCTUnwrap(repository.profile.preference(for: .portraitHalf))
        XCTAssertEqual(preference.dislikedCount, 1)
        XCTAssertEqual(preference.preferredStyle, nil)
    }

    @MainActor
    func testFeedbackForUnknownEventIsIgnored() async throws {
        let repository = try makeRepository()
        repository.setFeedback(for: UUID(), liked: true)
        XCTAssertTrue(repository.profile.isEmpty)
    }
}
