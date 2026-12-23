import AVFoundation
import Foundation
import QuartzCore

/// The two horizon-level angles reported by `AVCaptureDevice.RotationCoordinator`.
/// The preview angle is also the correct angle for the video data output used for
/// on-device overlays, because it matches what the user sees. The capture angle is
/// applied to the photo output so saved images are upright.
struct CameraRotationAngles: Sendable, Equatable {
    var preview: CGFloat
    var capture: CGFloat
}

/// Owns `AVCaptureDevice.RotationCoordinator` and publishes horizon-level angles for
/// the preview layer and the capture outputs. It runs on the main actor because the
/// coordinator measures the preview layer's position in the view hierarchy.
@MainActor
final class RotationObserver {
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var observations: [NSKeyValueObservation] = []
    private var device: AVCaptureDevice?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?

    /// Consumed by `CameraSessionManager` on its session queue. Only the newest value
    /// matters, so the stream buffers just one element.
    nonisolated let rotations: AsyncStream<CameraRotationAngles>
    nonisolated private let continuation: AsyncStream<CameraRotationAngles>.Continuation

    nonisolated init() {
        let (stream, continuation) = AsyncStream.makeStream(
            of: CameraRotationAngles.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        self.rotations = stream
        self.continuation = continuation
    }

    // MARK: - Inputs

    func setPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        layer.videoGravity = .resizeAspectFill
        applyMirroring()
        startObserving()
    }

    func setDevice(_ device: AVCaptureDevice) {
        self.device = device
        applyMirroring()
        startObserving()
    }

    // MARK: - Preview conversions

    /// Converts a point in the preview layer's coordinate space (the full-screen
    /// viewfinder) into the camera device's normalized point-of-interest space.
    func captureDevicePoint(forLayerPoint point: CGPoint) -> CGPoint? {
        guard let previewLayer, previewLayer.bounds.width > 0, previewLayer.bounds.height > 0 else {
            return nil
        }
        return previewLayer.captureDevicePointConverted(fromLayerPoint: point)
    }

    /// Converts a mirrored, top-left normalized point in the *previewed image* into
    /// device point-of-interest space, honoring aspect-fill cropping and mirroring.
    func captureDevicePoint(
        forNormalizedPreviewPoint point: CGPoint,
        imageSize: CGSize
    ) -> CGPoint? {
        guard let previewLayer, previewLayer.bounds.width > 0, previewLayer.bounds.height > 0 else {
            return nil
        }
        let layerPoint = CoordinateMapper.layerPoint(
            fromNormalizedPreviewPoint: point,
            imageSize: imageSize,
            layerSize: previewLayer.bounds.size
        )
        return previewLayer.captureDevicePointConverted(fromLayerPoint: layerPoint)
    }

    // MARK: - Observation

    private func applyMirroring() {
        guard let connection = previewLayer?.connection,
              connection.isVideoMirroringSupported,
              let device else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = device.position == .front
    }

    private func startObserving() {
        for observation in observations {
            observation.invalidate()
        }
        observations.removeAll()
        coordinator = nil

        guard let device, let previewLayer else { return }

        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        self.coordinator = coordinator

        // Read the initial values before registering KVO: observations only report
        // later changes, and we need the angles right away.
        updatePreviewAngle(coordinator.videoRotationAngleForHorizonLevelPreview)
        publishAngles()

        observations.append(
            coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, change in
                guard let angle = change.newValue else { return }
                MainActor.assumeIsolated {
                    self?.updatePreviewAngle(angle)
                    self?.publishAngles()
                }
            }
        )
        observations.append(
            coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] _, change in
                guard change.newValue != nil else { return }
                MainActor.assumeIsolated {
                    self?.publishAngles()
                }
            }
        )
    }

    private func publishAngles() {
        guard let coordinator else { return }
        continuation.yield(
            CameraRotationAngles(
                preview: coordinator.videoRotationAngleForHorizonLevelPreview,
                capture: coordinator.videoRotationAngleForHorizonLevelCapture
            )
        )
    }

    private func updatePreviewAngle(_ angle: CGFloat) {
        guard let connection = previewLayer?.connection,
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }
}
