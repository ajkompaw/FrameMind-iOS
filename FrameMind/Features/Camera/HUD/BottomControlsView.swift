import SwiftUI

/// Last-shot thumbnail, large shutter, and camera flip control.
struct BottomControlsView: View {
    let viewModel: CameraViewModel
    var compact: Bool = false

    var body: some View {
        HStack(alignment: .center, spacing: compact ? 4 : 12) {
            thumbnailView
                .frame(maxWidth: .infinity, alignment: .leading)

            ShutterButton(
                isCapturing: viewModel.isCapturing,
                isEnabled: viewModel.cameraStatus == .running && !viewModel.isSwitchingCamera,
                size: compact ? 78 : 86
            ) {
                viewModel.capturePhoto()
            }

            Button {
                viewModel.switchCamera()
            } label: {
                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                    Circle()
                        .fill(Color.black.opacity(0.26))
                    Circle()
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                    if viewModel.isSwitchingCamera {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: compact ? 46 : 52, height: compact ? 46 : 52)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isSwitchingCamera || viewModel.isCapturing)
            .opacity(viewModel.isSwitchingCamera ? 0.8 : 1)
            .accessibilityLabel("Switch camera")
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: compact ? 80 : 88)
    }

    @ViewBuilder
    private var thumbnailView: some View {
        let side: CGFloat = compact ? 46 : 52
        if let image = viewModel.lastThumbnail {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.32), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)
                .accessibilityLabel("Last captured photo")
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.26))
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
        }
    }
}

struct ShutterButton: View {
    let isCapturing: Bool
    let isEnabled: Bool
    var size: CGFloat = 86
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.22))
                Circle()
                    .stroke(Color.white.opacity(isEnabled ? 0.96 : 0.4), lineWidth: 3.5)
                    .frame(width: size - 8, height: size - 8)
                if isCapturing {
                    ProgressView()
                        .tint(FMTheme.ink)
                        .frame(width: size - 20, height: size - 20)
                        .background(Circle().fill(Color.white.opacity(0.88)))
                } else {
                    Circle()
                        .fill(isEnabled ? Color.white : Color.white.opacity(0.45))
                        .frame(width: size - 20, height: size - 20)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(ShutterPressStyle())
        .disabled(!isEnabled || isCapturing)
        .accessibilityLabel(isCapturing ? "Capturing photo" : "Take photo")
        .accessibilityHint("Captures a full-resolution photo and saves it to the FrameMind album.")
    }
}

private struct ShutterPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
