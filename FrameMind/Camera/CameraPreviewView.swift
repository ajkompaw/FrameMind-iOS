import AVFoundation
import SwiftUI
import UIKit

/// A UIView whose backing layer *is* the `AVCaptureVideoPreviewLayer`, so the preview
/// always matches the view's bounds without manual frame synchronization.
final class CameraPreviewContainerView: UIView {
    /// Called when the view joins a window. `RotationCoordinator` measures the preview
    /// layer's position in a view hierarchy, so the layer is connected at that point.
    var onWindowAvailable: (@MainActor () -> Void)?

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // Safe: `layerClass` above guarantees the backing layer type.
        layer as! AVCaptureVideoPreviewLayer
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        onWindowAvailable?()
    }
}

/// SwiftUI wrapper around the live camera preview. Joining a window hands the preview
/// layer to `CameraSessionManager`, which binds it to the rotation coordinator.
struct CameraPreviewView: UIViewRepresentable {
    let manager: CameraSessionManager

    func makeUIView(context: Context) -> CameraPreviewContainerView {
        let view = CameraPreviewContainerView()
        view.backgroundColor = .black
        view.previewLayer.session = manager.session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onWindowAvailable = { [weak manager, weak view] in
            guard let manager, let view else { return }
            manager.attachPreviewLayer(view.previewLayer)
        }
        return view
    }

    func updateUIView(_ uiView: CameraPreviewContainerView, context: Context) {
        if uiView.previewLayer.session !== manager.session {
            uiView.previewLayer.session = manager.session
        }
    }
}
