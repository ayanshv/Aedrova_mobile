import SwiftUI

/// Drag a message to the right to reply in a thread, as chat apps do.
private struct SwipeToReply: ViewModifier {
    let enabled: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0
    @State private var fired = 0

    private let threshold: CGFloat = 56

    func body(content: Content) -> some View {
        if enabled {
            content
                .offset(x: pull)
                .background(alignment: .leading) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.subheadline)
                        .foregroundStyle(pull >= threshold ? MobileTheme.accent : MobileTheme.muted)
                        .scaleEffect(min(1, pull / threshold))
                        .opacity(min(1, pull / (threshold * 0.6)))
                        .offset(x: 6)
                        .accessibilityHidden(true)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { value in
                            guard value.startLocation.x > 32,
                                  value.translation.width > 0,
                                  value.translation.width > abs(value.translation.height) * 1.6 else { return }
                            let raw = value.translation.width
                            let next = raw < threshold ? raw : threshold + (raw - threshold) * 0.25
                            if pull < threshold && next >= threshold { fired += 1 }
                            pull = min(next, threshold + 24)
                        }
                        .onEnded { _ in
                            let reached = pull >= threshold
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.2)) { pull = 0 }
                            if reached { action() }
                        }
                )
                .sensoryFeedback(.impact(weight: .medium), trigger: fired)
        } else {
            content
        }
    }
}

extension View {
    func swipeToReply(enabled: Bool = true, action: @escaping () -> Void) -> some View {
        modifier(SwipeToReply(enabled: enabled, action: action))
    }
}
