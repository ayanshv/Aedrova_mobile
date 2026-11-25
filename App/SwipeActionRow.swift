import SwiftUI

struct RowSwipeAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    let perform: () -> Void
}

/// Swipe left to reveal quick actions on a row that is not inside a `List`.
/// Every action is also exposed to VoiceOver as a custom action.
struct SwipeActionRow<Content: View>: View {
    let actions: [RowSwipeAction]
    var onSwipe: () -> Void = {}
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled: CGFloat = 0
    @State private var drag: CGFloat = 0
    @State private var snaps = 0

    private let buttonWidth: CGFloat = 78
    private var revealWidth: CGFloat { buttonWidth * CGFloat(actions.count) }
    private var offset: CGFloat { min(0, max(-revealWidth - 24, settled + drag)) }

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 0) {
                ForEach(actions) { action in
                    Button {
                        close()
                        action.perform()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: action.symbol).font(.body.weight(.semibold))
                            Text(action.title).font(.caption2.weight(.semibold)).lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .frame(width: buttonWidth)
                        .frame(maxHeight: .infinity)
                        .background(action.tint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(offset == 0)
                }
            }
            .frame(width: revealWidth)
            .opacity(offset < 0 ? 1 : 0)

            content()
                .background(MobileTheme.surface)
                .offset(x: offset)
                .allowsHitTesting(settled == 0)
                .overlay {
                    if settled != 0 { Color.clear.contentShape(.rect).offset(x: offset).onTapGesture { close() } }
                }
                .highPriorityGesture(
                    DragGesture(minimumDistance: 14)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            onSwipe()
                            drag = value.translation.width
                        }
                        .onEnded { value in
                            let travelled = settled + value.translation.width
                            let projected = settled + value.predictedEndTranslation.width
                            let open = abs(value.translation.width) > abs(value.translation.height)
                                && (travelled < -revealWidth / 2 || projected < -revealWidth)
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)) {
                                settled = open ? -revealWidth : 0
                                drag = 0
                            }
                            if open { snaps += 1 }
                        }
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .sensoryFeedback(.impact(weight: .light), trigger: snaps)
        .accessibilityElement(children: .contain)
        .modifier(SwipeAccessibility(actions: actions))
    }

    private func close() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)) {
            settled = 0
            drag = 0
        }
    }
}

private struct SwipeAccessibility: ViewModifier {
    let actions: [RowSwipeAction]

    func body(content: Content) -> some View {
        actions.reduce(AnyView(content)) { view, action in
            AnyView(view.accessibilityAction(named: Text(action.title)) { action.perform() })
        }
    }
}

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
