import SwiftUI

/// Brand gradients, picked by workspace so each one keeps its own color.
enum WorkspacePalette {
    private static let sets: [(Color, Color)] = [
        (Color(red: 0.13, green: 0.40, blue: 0.96), Color(red: 0.07, green: 0.27, blue: 0.78)),
        (Color(red: 0.07, green: 0.58, blue: 0.62), Color(red: 0.10, green: 0.36, blue: 0.80)),
        (Color(red: 0.20, green: 0.26, blue: 0.38), Color(red: 0.09, green: 0.12, blue: 0.22))
    ]

    static func gradient(for id: UUID) -> LinearGradient {
        let pair = sets[Int(id.uuid.0) % sets.count]
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Remembers when each workspace was last opened on this iPhone, so the list can lead with it.
enum WorkspaceHistory {
    private static func key(_ id: UUID, _ user: UUID) -> String { "workspace.opened.\(user.uuidString).\(id.uuidString)" }

    static func opened(_ id: UUID, user: UUID) -> Date? {
        let value = UserDefaults.standard.double(forKey: key(id, user))
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    static func markOpened(_ id: UUID, user: UUID) {
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: key(id, user))
    }

    static func summary(_ date: Date?) -> String {
        guard let date else { return "Ready to open" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return "Opened " + formatter.localizedString(for: date, relativeTo: .now)
    }
}

/// Soft brand-colored light behind the screen header.
struct WorkspaceAmbience: View {
    var body: some View {
        ZStack(alignment: .top) {
            MobileTheme.canvas
            RadialGradient(colors: [Color(red: 0.30, green: 0.50, blue: 0.98).opacity(0.20), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 360)
            RadialGradient(colors: [Color(red: 0.25, green: 0.78, blue: 0.78).opacity(0.14), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 320)
        }
        .ignoresSafeArea()
    }
}

struct WorkspaceHeroCard: View {
    let workspace: Workspace
    let lastOpened: Date?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 16) {
                Text(initials)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(WorkspacePalette.gradient(for: workspace.id), in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 3) {
                    Text(lastOpened == nil ? "Start here" : "Continue")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(MobileTheme.accent)
                    Text(workspace.name)
                        .font(MobileType.workspaceTitle)
                        .foregroundStyle(MobileTheme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(WorkspaceHistory.summary(lastOpened))
                        .font(.footnote)
                        .foregroundStyle(MobileTheme.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(MobileTheme.accent, in: Circle())
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
            .background(MobileTheme.surface, in: RoundedRectangle(cornerRadius: 28))
            .overlay(alignment: .top) {
                LinearGradient(colors: [MobileTheme.accent.opacity(0.0), MobileTheme.accent.opacity(0.55),
                                        MobileTheme.accent.opacity(0.0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1.5)
                    .padding(.horizontal, 36)
            }
            .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(MobileTheme.line.opacity(0.9), lineWidth: 1))
            .shadow(color: MobileTheme.accent.opacity(0.10), radius: 18, y: 8)
            .contentShape(.rect)
        }
        .buttonStyle(AedrovaPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(workspace.name), \(WorkspaceHistory.summary(lastOpened))")
        .accessibilityHint("Opens this workspace")
        .accessibilityAddTraits(.isButton)
    }

    private var initials: String {
        let value = workspace.name.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
        return value.isEmpty ? "?" : value
    }
}

struct WorkspaceRowCard: View {
    let workspace: Workspace
    let lastOpened: Date?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Text(initials)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(WorkspacePalette.gradient(for: workspace.id), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text(workspace.name)
                        .font(MobileType.headerTitle)
                        .foregroundStyle(MobileTheme.ink)
                        .lineLimit(1)
                    Text(WorkspaceHistory.summary(lastOpened))
                        .font(.footnote)
                        .foregroundStyle(MobileTheme.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(MobileTheme.muted)
            }
            .padding(14)
            .background(MobileTheme.surface, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(MobileTheme.line.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.04), radius: 10, y: 4)
            .contentShape(.rect)
        }
        .buttonStyle(AedrovaPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(workspace.name), \(WorkspaceHistory.summary(lastOpened))")
        .accessibilityHint("Opens this workspace")
        .accessibilityAddTraits(.isButton)
    }

    private var initials: String {
        let value = workspace.name.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
        return value.isEmpty ? "?" : value
    }
}

/// Runs a short entrance for each card, in order, unless motion is reduced.
struct CardEntrance: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(duration: 0.5, bounce: 0.12).delay(Double(index) * 0.06)) { shown = true }
            }
    }
}

extension View {
    func cardEntrance(_ index: Int) -> some View { modifier(CardEntrance(index: index)) }
}
