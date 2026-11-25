import SwiftUI

/// A softly pulsing placeholder that stands in for content while it loads.
private struct SkeletonShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? 0.6 : (dim ? 0.45 : 0.9))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: dim)
            .onAppear { dim = true }
    }
}

extension View {
    func skeleton() -> some View { modifier(SkeletonShimmer()) }
}

private struct SkeletonBar: View {
    var width: CGFloat? = nil
    var height: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: height / 2)
            .fill(MobileTheme.control)
            .frame(width: width, height: height)
    }
}

/// Placeholder message rows shown while a conversation loads.
struct MessageListSkeleton: View {
    private let widths: [[CGFloat]] = [[220, 150], [260, 180, 90], [200], [240, 120]]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(widths.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 12) {
                    Circle().fill(MobileTheme.control).frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 9) {
                        SkeletonBar(width: 96, height: 11)
                        ForEach(widths[index].indices, id: \.self) { line in
                            SkeletonBar(width: widths[index][line])
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .skeleton()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading messages")
    }
}

/// Placeholder rows for the channel and direct message lists.
struct ConversationListSkeleton: View {
    var rows = 5

    var body: some View {
        VStack(spacing: 4) {
            ForEach(0..<rows, id: \.self) { index in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10).fill(MobileTheme.control).frame(width: 36, height: 36)
                    SkeletonBar(width: CGFloat(110 + (index * 37) % 90), height: 13)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 52)
            }
        }
        .background(MobileTheme.surface, in: RoundedRectangle(cornerRadius: 15))
        .skeleton()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading conversations")
    }
}

/// Placeholder cards for the workspace list.
struct WorkspaceListSkeleton: View {
    var body: some View {
        VStack(spacing: 12) {
            ForEach(0..<2, id: \.self) { index in
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 14).fill(MobileTheme.control).frame(width: 46, height: 46)
                    SkeletonBar(width: index == 0 ? 150 : 110, height: 14)
                    Spacer()
                }
                .padding(14)
                .background(MobileTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .skeleton()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading workspaces")
    }
}
