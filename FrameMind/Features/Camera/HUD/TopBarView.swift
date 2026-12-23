import SwiftUI

/// Brand mark + primary icon buttons + the live scene / lighting status strip.
struct TopBarView: View {
    let viewModel: CameraViewModel
    let openAesthetic: () -> Void
    let openPro: () -> Void
    let openLearned: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 7) {
                BrandMark()
                Spacer(minLength: 4)
                GlassIconButton(
                    symbol: "wand.and.stars",
                    isActive: viewModel.autoGradeEnabled && viewModel.selectedLook != nil,
                    accessibilityLabel: "Aesthetic Studio: looks, poses and ideas"
                ) {
                    openAesthetic()
                }
                GlassIconButton(
                    symbol: "square.grid.3x3",
                    isActive: viewModel.overlayOptions.showGrid,
                    accessibilityLabel: "Rule-of-thirds grid"
                ) {
                    viewModel.toggleGrid()
                }
                GlassIconButton(
                    symbol: "slider.horizontal.3",
                    accessibilityLabel: "Camera controls"
                ) {
                    openPro()
                }
                GlassIconButton(
                    symbol: "brain.head.profile",
                    accessibilityLabel: "Learned style"
                ) {
                    openLearned()
                }
            }
            StatusStripView(snapshot: viewModel.snapshot)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

struct BrandMark: View {
    var body: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(FMTheme.accent)
                Image(systemName: "camera.aperture")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(FMTheme.ink)
            }
            .frame(width: 32, height: 32)

            Text("FrameMind")
                .font(FMTheme.rounded(17, .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .shadow(color: .black.opacity(0.55), radius: 6, x: 0, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("FrameMind")
    }
}

/// Scene classification pill, lighting health pill and a tiny luma histogram.
struct StatusStripView: View {
    let snapshot: SceneSnapshot?

    var body: some View {
        Group {
            if let snapshot {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        sceneBadge(for: snapshot)
                        lightingBadge(for: snapshot.lighting)
                        Spacer(minLength: 4)
                        HistogramView(bins: snapshot.lighting.histogram)
                            .frame(width: 46, height: 20)
                    }
                    HStack(spacing: 8) {
                        sceneBadge(for: snapshot)
                        Spacer(minLength: 4)
                        lightingBadge(for: snapshot.lighting)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    StatusBadge(symbol: "sparkles", text: "READING THE SCENE", tint: FMTheme.accent)
                    Spacer(minLength: 4)
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white.opacity(0.7))
                }
            }
        }
        .frame(height: 28)
    }

    private func sceneBadge(for snapshot: SceneSnapshot) -> some View {
        StatusBadge(
            symbol: snapshot.intent.symbol,
            text: snapshot.intent.displayName.uppercased(),
            tint: .white
        )
    }

    private func lightingBadge(for lighting: LightingMetrics) -> some View {
        let tint: Color = lighting.condition == .balanced ? FMTheme.accent : FMTheme.amber
        return StatusBadge(
            symbol: lighting.condition.symbol,
            text: lighting.condition.displayName.uppercased(),
            tint: tint
        )
    }
}

struct StatusBadge: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(FMTheme.rounded(10.5, .bold))
                .tracking(0.55)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule().fill(Color.black.opacity(0.44)))
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.6))
    }
}

private extension LightingCondition {
    var symbol: String {
        switch self {
        case .balanced: return "checkmark.circle.fill"
        case .lowLight: return "moon.stars.fill"
        case .backlit: return "sun.haze.fill"
        case .harsh: return "cloud.sun.fill"
        case .overexposed: return "sun.max.fill"
        case .underexposed: return "lightbulb.fill"
        }
    }
}

/// Tiny live histogram drawn from `LightingMetrics.histogram` (peak-normalized bins).
struct HistogramView: View {
    let bins: [Double]

    var body: some View {
        Canvas { context, size in
            guard !bins.isEmpty, size.width > 0, size.height > 0 else { return }
            let step = size.width / CGFloat(bins.count)
            for (index, value) in bins.enumerated() {
                let clamped = min(max(value, 0), 1)
                let barHeight = max(1.4, clamped * size.height)
                let rect = CGRect(
                    x: CGFloat(index) * step,
                    y: size.height - barHeight,
                    width: max(step - 0.7, 0.7),
                    height: barHeight
                )
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 0.7),
                    with: .color(FMTheme.accent.opacity(0.84))
                )
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }
}
