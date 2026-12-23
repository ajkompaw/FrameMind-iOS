import SwiftUI

/// Rounded-square brand mark used on the onboarding gate and sheets.
struct AppLogoBadge: View {
    var size: CGFloat = 72

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [FMTheme.accent, Color(red: 0.69, green: 0.93, blue: 0.27)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "camera.aperture")
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundStyle(FMTheme.ink)
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .stroke(Color.white.opacity(0.24), lineWidth: 1)
        }
        .frame(width: size, height: size)
        .shadow(color: FMTheme.accent.opacity(0.26), radius: size * 0.22, x: 0, y: size * 0.10)
    }
}

/// Small glass circular icon button used in the viewfinder's top bar.
struct GlassIconButton: View {
    let symbol: String
    var isActive: Bool = false
    var isBusy: Bool = false
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                Circle()
                    .fill(isActive ? FMTheme.accent.opacity(0.18) : Color.black.opacity(0.22))
                Circle()
                    .stroke(
                        isActive ? FMTheme.accent.opacity(0.78) : Color.white.opacity(0.14),
                        lineWidth: 0.8
                    )
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.white)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isActive ? FMTheme.accent : Color.white)
                }
            }
            .frame(width: 42, height: 42)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Compact lime toggle used in the AI Auto-Tune capsule.
struct MiniSwitch: View {
    let isOn: Bool

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? FMTheme.accent.opacity(0.26) : Color.white.opacity(0.14))
                .frame(width: 28, height: 16)
                .overlay(
                    Capsule()
                        .stroke(isOn ? FMTheme.accent.opacity(0.8) : Color.white.opacity(0.2), lineWidth: 0.8)
                )
            Circle()
                .fill(isOn ? FMTheme.accent : Color.white.opacity(0.7))
                .frame(width: 11, height: 11)
                .padding(2.5)
        }
        .frame(width: 28, height: 16)
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: isOn)
    }
}

/// Primary call-to-action used on the permission gate.
struct AccentPillButtonStyle: ButtonStyle {
    var isEnabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FMTheme.rounded(16, .bold))
            .foregroundStyle(FMTheme.ink.opacity(isEnabled ? 1 : 0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                Capsule().fill(isEnabled ? (configuration.isPressed ? FMTheme.accentPressed : FMTheme.accent) : Color.white.opacity(0.25))
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

/// Supporting button style for the permission gate.
struct SecondaryPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FMTheme.rounded(15, .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                Capsule()
                    .fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.07))
                    .overlay(Capsule().stroke(FMTheme.hairline, lineWidth: 0.8))
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

/// Reusable card used by both bottom sheets.
struct SheetCard<Content: View>: View {
    let title: String
    let symbol: String
    let content: Content

    init(title: String, symbol: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(FMTheme.accent)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(FMTheme.accent.opacity(0.12)))
                Text(title.uppercased())
                    .font(FMTheme.rounded(11.5, .bold))
                    .tracking(0.9)
                    .foregroundStyle(.white.opacity(0.82))
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(FMTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.7)
        )
    }
}

/// Header shared by both sheets.
struct SheetHeader: View {
    let title: String
    let subtitle: String
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(FMTheme.rounded(26, .heavy))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(FMTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .overlay(Circle().stroke(FMTheme.hairline, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }
}
