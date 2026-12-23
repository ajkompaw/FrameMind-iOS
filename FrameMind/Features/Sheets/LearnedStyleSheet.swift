import SwiftUI

/// Lightweight "Learned Style" sheet: shows the on-device taste profile derived from
/// rated captures and style picks, with a destructive reset.
struct LearnedStyleSheet: View {
    let repository: PreferenceRepository
    let onReset: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showResetConfirmation = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(
                    title: "Learned Style",
                    subtitle: "A private taste profile stored on this iPhone. Rate a shot and FrameMind adapts its style picks, exposure nudges and zoom.",
                    onClose: { dismiss() }
                )

                if repository.profile.isEmpty {
                    emptyState
                } else {
                    summaryTiles
                    sceneList
                    privacyNote
                    resetButton
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 34)
        }
        .background(FMTheme.ink.ignoresSafeArea())
        .confirmationDialog(
            "Reset learned style data?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Reset Learned Data", role: .destructive) {
                repository.resetAll()
                onReset()
                Haptics.warning()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently clears every rated photo, style pick and preference stored on this iPhone.")
        }
    }

    // MARK: - Summary

    private var summaryTiles: some View {
        let profile = repository.profile
        return HStack(spacing: 10) {
            summaryTile(value: "\(profile.totalRatedCaptures)", label: "Rated")
            summaryTile(value: likePercent, label: "Liked")
            summaryTile(value: "\(profile.scenes.count)", label: "Scenes")
        }
    }

    private var likePercent: String {
        guard let rate = repository.profile.overallLikeRate else { return "—" }
        return "\(Int((rate * 100).rounded()))%"
    }

    private func summaryTile(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(FMTheme.rounded(24, .heavy))
                .monospacedDigit()
                .foregroundStyle(FMTheme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label.uppercased())
                .font(FMTheme.rounded(9.5, .bold))
                .tracking(0.9)
                .foregroundStyle(FMTheme.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(FMTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.7)
        )
    }

    private var sceneList: some View {
        VStack(spacing: 10) {
            ForEach(repository.profile.scenes) { preference in
                ScenePreferenceCard(preference: preference)
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(FMTheme.accent.opacity(0.12))
                    .frame(width: 68, height: 68)
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(FMTheme.accent)
            }
            Text("No style memories yet")
                .font(FMTheme.rounded(18, .bold))
                .foregroundStyle(.white)
            Text("Take a photo, then tap the thumbs up or down on the feedback pill. FrameMind stores that choice locally and starts ranking styles, exposure and zoom around your taste.")
                .font(.system(size: 13))
                .foregroundStyle(FMTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Until then, suggestions follow the base scene rules.")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(FMTheme.textTertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(FMTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.7)
        )
        .padding(.top, 6)
    }

    // MARK: - Footer

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(FMTheme.accent)
                .padding(.top, 2)
            Text("Base suggestions start from the bundled photographer knowledge base. Your ratings and style picks are stored in a local SwiftData store on this iPhone — no account, no analytics, no network calls.")
                .font(.system(size: 12))
                .foregroundStyle(FMTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private var resetButton: some View {
        Button(role: .destructive) {
            showResetConfirmation = true
        } label: {
            Label("Reset Learned Data", systemImage: "trash")
                .font(FMTheme.rounded(14, .semibold))
                .foregroundStyle(FMTheme.rose)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(FMTheme.rose.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(FMTheme.rose.opacity(0.34), lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }
}

/// One scene's learned preferences: favorite style, typical EV / zoom and framing score.
private struct ScenePreferenceCard: View {
    let preference: ScenePreference

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(FMTheme.accent.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: preference.scene.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(FMTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(preference.scene.displayName)
                        .font(FMTheme.rounded(15, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(countLine)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FMTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 6)

                if let likeRate = preference.likeRate {
                    Text("\(Int((likeRate * 100).rounded()))% liked")
                        .font(FMTheme.rounded(10.5, .bold))
                        .foregroundStyle(FMTheme.accent)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(Capsule().fill(FMTheme.accent.opacity(0.12)))
                        .overlay(Capsule().stroke(FMTheme.accent.opacity(0.28), lineWidth: 0.6))
                } else {
                    Text("no ratings yet")
                        .font(FMTheme.rounded(10.5, .bold))
                        .foregroundStyle(FMTheme.textTertiary)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                }
            }

            if let style = preference.preferredStyle {
                HStack(spacing: 8) {
                    Image(systemName: style.symbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FMTheme.ink)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(FMTheme.accent))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("FAVORITE STYLE")
                            .font(FMTheme.rounded(8.5, .bold))
                            .tracking(0.7)
                            .foregroundStyle(FMTheme.textTertiary)
                        Text(style.displayName)
                            .font(FMTheme.rounded(13, .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }

            HStack(spacing: 8) {
                metricPill(title: "EXPOSURE", value: evText)
                metricPill(title: "ZOOM", value: zoomText)
                if let score = preference.averageCompositionScore {
                    metricPill(title: "FRAMING", value: "\(Int((score * 100).rounded()))")
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(FMTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.7)
        )
    }

    private var countLine: String {
        var parts: [String] = []
        parts.append("\(preference.captureCount) capture\(preference.captureCount == 1 ? "" : "s")")
        if preference.stylePickCount > 0 {
            parts.append("\(preference.stylePickCount) style pick\(preference.stylePickCount == 1 ? "" : "s")")
        }
        return parts.joined(separator: " · ")
    }

    private var evText: String {
        guard let ev = preference.preferredExposureBias else { return "—" }
        if abs(ev) < 0.05 { return "0.0 EV" }
        return String(format: "%+.1f EV", ev)
    }

    private var zoomText: String {
        guard let zoom = preference.preferredZoom else { return "—" }
        return String(format: "%.1f×", zoom)
    }

    private func metricPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(FMTheme.rounded(8.5, .bold))
                .tracking(0.7)
                .foregroundStyle(FMTheme.textTertiary)
            Text(value)
                .font(FMTheme.rounded(13, .semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
    }
}
