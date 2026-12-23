import SwiftUI

/// AI Auto-Tune toggle + live hardware readout + the slow-shutter safety badge.
struct AutoTuneStripView: View {
    let viewModel: CameraViewModel
    let openPro: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if viewModel.shutterRisk, let warning = viewModel.shutterWarning {
                ShutterWarningBadge(text: warning)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            HStack(spacing: 8) {
                Button {
                    viewModel.setAutoTuneEnabled(!viewModel.autoTuneEnabled)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(viewModel.autoTuneEnabled ? FMTheme.accent : Color.white.opacity(0.65))
                        Text("AI Auto-Tune")
                            .font(FMTheme.rounded(13, .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        MiniSwitch(isOn: viewModel.autoTuneEnabled)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(Capsule().fill(Color.black.opacity(0.46)))
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(
                                viewModel.autoTuneEnabled ? FMTheme.accent.opacity(0.55) : Color.white.opacity(0.12),
                                lineWidth: 0.8
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("AI Auto-Tune")
                .accessibilityValue(viewModel.autoTuneEnabled ? "On" : "Off")
                .accessibilityHint("Automatically tunes zoom, exposure bias and focus point for the chosen style.")

                Button(action: openPro) {
                    HStack(spacing: 6) {
                        if viewModel.locks.anyLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(FMTheme.amber)
                        }
                        Text(viewModel.hardwareSummary)
                            .font(FMTheme.rounded(12.5, .medium))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .frame(maxWidth: .infinity)
                    .background(Capsule().fill(Color.black.opacity(0.46)))
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Camera controls. Zoom \(viewModel.zoomReadout), exposure \(viewModel.exposureReadout), shutter \(viewModel.shutterReadout)")
            }
        }
        .animation(.easeInOut(duration: 0.22), value: viewModel.shutterRisk)
    }
}

struct ShutterWarningBadge: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(FMTheme.rounded(11.5, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .foregroundStyle(FMTheme.amber)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(FMTheme.amber.opacity(0.45), lineWidth: 0.8))
        .accessibilityLabel("Shutter warning: \(text)")
    }
}
