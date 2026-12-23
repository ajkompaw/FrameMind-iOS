import Foundation
import Observation
import SwiftData

/// Main-actor gateway to the local SwiftData store. Every mutation refetches the
/// events and recomputes `profile`, which SwiftUI observes to re-rank styles and
/// which `AutoTuner` consults for EV / zoom nudges.
@MainActor
@Observable
final class PreferenceRepository {
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var storedEvents: [PreferenceEvent] = []

    /// Learned preferences derived from the stored events. Empty until the first capture.
    private(set) var profile: LearnedProfile = .empty

    init(container: ModelContainer) {
        self.context = container.mainContext
        refresh()
    }

    // MARK: - Mutations

    /// Logs a capture immediately after it is saved. Feedback starts as pending (0).
    @discardableResult
    func recordCapture(
        scene: SceneIntent,
        style: PhotoStyle,
        zoom: Double,
        exposureBias: Double,
        iso: Double,
        shutterSeconds: Double,
        compositionScore: Double,
        lighting: LightingMetrics,
        at date: Date = .now
    ) -> UUID {
        let event = PreferenceEvent(
            createdAt: date,
            sceneKey: scene.storageKey,
            styleRaw: style.rawValue,
            sourceRaw: PreferenceSource.capture.rawValue,
            feedback: 0,
            zoom: zoom,
            exposureBias: exposureBias,
            iso: iso,
            shutterSeconds: shutterSeconds,
            compositionScore: compositionScore,
            lightingConditionRaw: lighting.condition.rawValue,
            lightingContrast: lighting.subjectContrast
        )
        context.insert(event)
        persistAndRefresh()
        return event.id
    }

    /// Logs a manual style pick as a weak positive signal for that style in that scene.
    func recordStylePick(
        scene: SceneIntent,
        style: PhotoStyle,
        zoom: Double,
        exposureBias: Double,
        at date: Date = .now
    ) {
        let event = PreferenceEvent(
            createdAt: date,
            sceneKey: scene.storageKey,
            styleRaw: style.rawValue,
            sourceRaw: PreferenceSource.stylePick.rawValue,
            feedback: 1,
            zoom: zoom,
            exposureBias: exposureBias,
            compositionScore: 0
        )
        context.insert(event)
        persistAndRefresh()
    }

    /// Applies the post-shot thumbs up / thumbs down to a pending capture.
    func setFeedback(for id: UUID, liked: Bool) {
        guard let event = storedEvents.first(where: { $0.id == id }) else { return }
        event.feedback = liked ? 1 : -1
        persistAndRefresh()
    }

    /// Permanently clears every learned event on this device.
    func resetAll() {
        for event in storedEvents {
            context.delete(event)
        }
        persistAndRefresh()
    }

    // MARK: - Loading

    private func persistAndRefresh() {
        do {
            try context.save()
        } catch {
            context.rollback()
        }
        refresh()
    }

    private func refresh() {
        let descriptor = FetchDescriptor<PreferenceEvent>(
            sortBy: [SortDescriptor(\PreferenceEvent.createdAt, order: .forward)]
        )
        do {
            storedEvents = try context.fetch(descriptor)
        } catch {
            storedEvents = []
        }
        profile = LearnedProfile.compute(from: storedEvents.compactMap(\.sample))
    }
}
