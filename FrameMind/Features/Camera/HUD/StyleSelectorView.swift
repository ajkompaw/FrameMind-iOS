import SwiftUI

/// "Looks like a portrait → Try:" followed by a horizontally scrolling row of ranked
/// style pills. The selected pill is persisted by the view model as a manual choice
/// until the scene intent changes.
struct StyleSelectorView: View {
    let suggestions: [StyleSuggestion]
    let selectedStyle: PhotoStyle
    let headline: String
    let onSelect: (PhotoStyle) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(headline)
                    .font(FMTheme.rounded(12, .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                if suggestions.contains(where: { $0.isLearnedFavorite }) {
                    Text("· tuned to you")
                        .font(FMTheme.rounded(11, .bold))
                        .foregroundStyle(FMTheme.accent.opacity(0.92))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 20)
            .shadow(color: .black.opacity(0.65), radius: 3, x: 0, y: 1)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions) { suggestion in
                        StylePill(
                            style: suggestion.style,
                            isSelected: suggestion.style == selectedStyle,
                            isLearned: suggestion.isLearnedFavorite
                        ) {
                            onSelect(suggestion.style)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 2)
            }
        }
    }
}

private struct StylePill: View {
    let style: PhotoStyle
    let isSelected: Bool
    let isLearned: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: style.symbol)
                    .font(.system(size: 12, weight: .bold))
                Text(style.displayName)
                    .font(FMTheme.rounded(13.5, .semibold))
                    .lineLimit(1)
                if isLearned {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .bold))
                        .opacity(0.9)
                }
            }
            .foregroundStyle(isSelected ? FMTheme.ink : Color.white)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background {
                if isSelected {
                    Capsule().fill(FMTheme.accent)
                } else {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().fill(Color.black.opacity(0.34)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.7))
                }
            }
            .shadow(
                color: isSelected ? FMTheme.accent.opacity(0.26) : Color.black.opacity(0.24),
                radius: isSelected ? 9 : 5,
                x: 0,
                y: 3
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(style.displayName) style\(isSelected ? ", selected" : "")")
        .accessibilityHint(style.tagline)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
