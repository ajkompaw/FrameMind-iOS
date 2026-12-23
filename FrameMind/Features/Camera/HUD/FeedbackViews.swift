import SwiftUI

/// Brief, unobtrusive post-shot feedback prompt. Tapping a thumb records the
/// preference in the local SwiftData store and nudges the style ranking.
struct PostShotFeedbackPill: View {
    let feedback: PendingFeedback
    let style: PhotoStyle
    let onLike: () -> Void
    let onDislike: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(FMTheme.accent)

            VStack(alignment: .leading, spacing: 1) {
                Text(savedCaption)
                    .font(FMTheme.rounded(8.5, .bold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.56))
                Text("Like this \(style.displayName.lowercased()) look?")
                    .font(FMTheme.rounded(13, .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }

            Spacer(minLength: 4)

            Button(action: onLike) {
                Image(systemName: "hand.thumbsup.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FMTheme.accent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(FMTheme.accent.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Like this look")

            Button(action: onDislike) {
                Image(systemName: "hand.thumbsdown.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dislike this look")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.black.opacity(0.52))
        )
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(FMTheme.accent.opacity(0.28), lineWidth: 0.8)
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
    }

    private var savedCaption: String {
        if let lookName = feedback.lookName, !lookName.isEmpty {
            return "SAVED · \(lookName.uppercased())"
        }
        return "SAVED TO FRAMEMIND"
    }
}

/// Short-lived status message (errors, saves, learning acknowledgements).
struct ToastPill: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
            Text(toast.text)
                .font(FMTheme.rounded(13, .semibold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.6))
        )
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(tint.opacity(0.32), lineWidth: 0.8)
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        switch toast.style {
        case .success: return FMTheme.accent
        case .info: return FMTheme.sky
        case .error: return FMTheme.rose
        }
    }

    private var iconName: String {
        switch toast.style {
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }
}
