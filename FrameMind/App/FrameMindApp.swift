import SwiftData
import SwiftUI

@main
@MainActor
struct FrameMindApp: App {
    private let container: ModelContainer
    @State private var repository: PreferenceRepository

    init() {
        let container = Self.makeContainer()
        self.container = container
        _repository = State(initialValue: PreferenceRepository(container: container))
    }

    /// Opens the on-disk store, falling back to an in-memory store if the persistent
    /// store cannot be opened (for example after an interrupted migration) so the
    /// camera experience still works.
    private static func makeContainer() -> ModelContainer {
        let schema = Schema([PreferenceEvent.self])
        do {
            let configuration = ModelConfiguration("FrameMind", schema: schema)
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: [fallback])
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(repository: repository)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }
}
