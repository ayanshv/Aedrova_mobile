import SwiftUI

/// Brand gradients, picked by workspace so each one keeps its own color.
enum WorkspacePalette {
    private static let sets: [(Color, Color)] = [
        (Color(red: 0.18, green: 0.42, blue: 0.94), Color(red: 0.42, green: 0.35, blue: 0.88)),
        (Color(red: 0.12, green: 0.62, blue: 0.58), Color(red: 0.18, green: 0.42, blue: 0.94)),
        (Color(red: 0.48, green: 0.36, blue: 0.88), Color(red: 0.25, green: 0.33, blue: 0.85))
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
            RadialGradient(colors: [Color(red: 0.55, green: 0.42, blue: 0.95).opacity(0.16), .clear],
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
            ZStack(alignment: .topLeading) {
                WorkspacePalette.gradient(for: workspace.id)
                Image("LaunchMark")
                    .resizable().scaledToFit()
                    .frame(width: 200)
                    .opacity(0.20)
                    .blendMode(.plusLighter)
                    .offset(x: 175, y: -30)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 0) {
                    AedrovaInitials(name: workspace.name, size: 54, emphasized: false)
                        .opacity(0)
                        .overlay {
                            Text(initials)
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 54, height: 54)
                                .background(.white.opacity(0.20), in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.28)))
                        }
                    Spacer(minLength: 22)
                    Text(lastOpened == nil ? "START HERE" : "CONTINUE")
                        .font(.system(.caption2, weight: .bold)).tracking(1.2)
                        .foregroundStyle(.white.opacity(0.78))
                    Text(workspace.name)
                        .font(MobileType.workspaceTitle)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 2)
                    HStack {
                        Text(WorkspaceHistory.summary(lastOpened))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.82))
                        Spacer()
                        Image(systemName: "arrow.right")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.white.opacity(0.22), in: Circle())
                    }
                    .padding(.top, 6)
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .shadow(color: Color(red: 0.2, green: 0.3, blue: 0.9).opacity(0.28), radius: 22, y: 12)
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
