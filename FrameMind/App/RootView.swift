import SwiftUI

@MainActor
struct RootView: View {
    @State private var viewModel: CameraViewModel

    init(repository: PreferenceRepository) {
        _viewModel = State(initialValue: CameraViewModel(repository: repository))
    }

    var body: some View {
        CameraScreen(viewModel: viewModel)
    }
}
