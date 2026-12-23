import CoreGraphics
import Foundation

/// Result of laying an image out with `AVLayerVideoGravity.resizeAspectFill`.
struct AspectFillLayout: Sendable, Equatable {
    let scale: CGFloat
    let offsetX: CGFloat
    let offsetY: CGFloat
    let scaledSize: CGSize
}

/// Converts between Vision's normalized space (bottom-left origin, unmirrored) and
/// the top-left, mirrored space of the on-screen preview. The preview is aspect-filled
/// and the connection's rotation is driven by `AVCaptureDevice.RotationCoordinator`,
/// so oriented buffers and the on-screen image share the same aspect ratio.
enum CoordinateMapper {
    static func aspectFillLayout(imageSize: CGSize, viewSize: CGSize) -> AspectFillLayout {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 0, viewSize.height > 0 else {
            return AspectFillLayout(scale: 1, offsetX: 0, offsetY: 0, scaledSize: viewSize)
        }
        let scale = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let scaled = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return AspectFillLayout(
            scale: scale,
            offsetX: (viewSize.width - scaled.width) / 2,
            offsetY: (viewSize.height - scaled.height) / 2,
            scaledSize: scaled
        )
    }

    /// Vision (bottom-left, unmirrored) → preview image normalized (top-left, mirrored).
    static func previewNormalizedPoint(fromVisionPoint point: CGPoint, mirrored: Bool) -> CGPoint {
        let x = min(max(point.x, 0), 1)
        let y = min(max(point.y, 0), 1)
        return CGPoint(x: mirrored ? 1 - x : x, y: 1 - y)
    }

    /// Vision point → point in the full viewfinder view, honoring aspect-fill cropping
    /// and the preview layer's front-camera mirroring.
    static func viewPoint(
        fromVisionPoint point: CGPoint,
        imageSize: CGSize,
        viewSize: CGSize,
        mirrored: Bool
    ) -> CGPoint {
        let layout = aspectFillLayout(imageSize: imageSize, viewSize: viewSize)
        let normalized = previewNormalizedPoint(fromVisionPoint: point, mirrored: mirrored)
        return CGPoint(
            x: layout.offsetX + normalized.x * layout.scaledSize.width,
            y: layout.offsetY + normalized.y * layout.scaledSize.height
        )
    }

    /// Vision rect → rect in the full viewfinder view, honoring aspect-fill cropping
    /// and the preview layer's front-camera mirroring.
    static func viewRect(
        fromVisionRect rect: VisionRect,
        imageSize: CGSize,
        viewSize: CGSize,
        mirrored: Bool
    ) -> CGRect {
        let layout = aspectFillLayout(imageSize: imageSize, viewSize: viewSize)
        let left = mirrored ? 1 - rect.maxX : rect.minX
        let right = mirrored ? 1 - rect.minX : rect.maxX
        let top = 1 - rect.maxY
        let bottom = 1 - rect.minY
        return CGRect(
            x: layout.offsetX + left * layout.scaledSize.width,
            y: layout.offsetY + top * layout.scaledSize.height,
            width: max(0, right - left) * layout.scaledSize.width,
            height: max(0, bottom - top) * layout.scaledSize.height
        )
    }

    /// A top-left, already-mirrored normalized image point → point in an aspect-filled
    /// preview layer. Used to feed `AVCaptureVideoPreviewLayer.captureDevicePointConverted`.
    static func layerPoint(
        fromNormalizedPreviewPoint point: CGPoint,
        imageSize: CGSize,
        layerSize: CGSize
    ) -> CGPoint {
        let layout = aspectFillLayout(imageSize: imageSize, viewSize: layerSize)
        return CGPoint(
            x: layout.offsetX + min(max(point.x, 0), 1) * layout.scaledSize.width,
            y: layout.offsetY + min(max(point.y, 0), 1) * layout.scaledSize.height
        )
    }
}
