import SwiftUI

/// A calm, centered prompt for a screen that has nothing to show yet.
struct PanelEmptyState: View {
    let symbol: String
    let title: String
    let detail: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [MobileTheme.accent.opacity(0.22), .clear],
                                         center: .center, startRadius: 0, endRadius: 78))
                    .frame(width: 156, height: 156)
                RoundedRectangle(cornerRadius: 26)
                    .fill(MobileTheme.surface)
                    .frame(width: 76, height: 76)
                    .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(MobileTheme.line.opacity(0.9), lineWidth: 1))
                    .shadow(color: MobileTheme.accent.opacity(0.16), radius: 16, y: 8)
                    .overlay {
                        Image(systemName: symbol)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(MobileTheme.accent)
                    }
            }
            VStack(spacing: 6) {
                Text(title)
                    .font(MobileType.workspaceTitle)
                    .foregroundStyle(MobileTheme.ink)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(MobileTheme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: 420)
        .opacity(shown || reduceMotion ? 1 : 0)
        .offset(y: shown || reduceMotion ? 0 : 10)
        .onAppear {
            guard !shown else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.1)) { shown = true }
        }
        .accessibilityElement(children: .combine)
    }
}
