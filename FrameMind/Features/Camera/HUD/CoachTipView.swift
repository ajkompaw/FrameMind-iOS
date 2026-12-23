import SwiftUI

/// The single, non-intrusive coaching pill. Only one tip is ever passed in, and the
/// engine guarantees stability so this view fades rather than flickers.
struct CoachTipView: View {
    let tip: CoachTip?

    var body: some View {
        ZStack {
            if let tip {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: tip.symbol)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(tip.category.tint)
                        .padding(.top, 1)
                    Text(tip.text)
                        .font(FMTheme.rounded(14, .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.black.opacity(0.52))
                )
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(tip.category.tint.opacity(0.34), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.32), radius: 12, x: 0, y: 6)
                .id(tip.id)
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)),
                        removal: .opacity
                    )
                )
            }
        }
        .animation(.easeInOut(duration: 0.28), value: tip?.id)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tip.map { "Coaching tip: \($0.text)" } ?? "")
        .accessibilityHidden(tip == nil)
    }
}
