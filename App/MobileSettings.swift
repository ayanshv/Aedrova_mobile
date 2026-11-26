import SwiftUI

/// Keys for the preferences stored on this iPhone.
enum MobileSettingKey {
    static let appearance = "settings.appearance"
    static let messageScale = "settings.messageScale"
    static let dmBubbles = "settings.dmBubbles"
    static let channelBubbles = "settings.channelBubbles"
    static let compact = "settings.compactMessages"
    static let swipeToReply = "settings.swipeToReply"
    static let haptics = "settings.haptics"
    static let unreadBadges = "settings.unreadBadges"
    static let showTyping = "settings.showTyping"
    static let shareTyping = "settings.shareTyping"
    static let hideInSwitcher = "settings.hideInSwitcher"
}

extension View {
    /// Plays haptic feedback unless the person turned haptics off in Settings.
    func haptic<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                              when condition: @escaping (T, T) -> Bool = { _, _ in true }) -> some View {
        modifier(HapticModifier(feedback: feedback, trigger: trigger, condition: condition))
    }

    /// Message body text at the size chosen in Settings.
    func messageFont() -> some View { modifier(MessageFontModifier()) }
}

private struct HapticModifier<T: Equatable>: ViewModifier {
    let feedback: SensoryFeedback
    let trigger: T
    let condition: (T, T) -> Bool
    @AppStorage(MobileSettingKey.haptics) private var enabled = true

    func body(content: Content) -> some View {
        content.sensoryFeedback(feedback, trigger: trigger) { old, new in enabled && condition(old, new) }
    }
}

private struct MessageFontModifier: ViewModifier {
    @AppStorage(MobileSettingKey.messageScale) private var scale = 1.0
    @ScaledMetric(relativeTo: .callout) private var base: CGFloat = 16

    func body(content: Content) -> some View {
        content.font(.system(size: base * scale))
    }
}

/// Maps the saved appearance choice to a color scheme. System follows the iPhone.
func mobileColorScheme(_ value: String) -> ColorScheme? {
    switch value {
    case "light": .light
    case "dark": .dark
    default: nil
    }
}

/// Applies the choice to every window so open sheets change too, and System truly goes back to the iPhone.
@MainActor func applyMobileAppearance(_ value: String) {
    let style: UIUserInterfaceStyle = switch value {
    case "light": .light
    case "dark": .dark
    default: .unspecified
    }
    for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
        for window in scene.windows { window.overrideUserInterfaceStyle = style }
    }
}

struct AppSettingsView<Muted: View>: View {
    let store: WorkspaceStore
    @ViewBuilder let muted: () -> Muted
    @AppStorage(MobileSettingKey.appearance) private var appearance = "system"
    @AppStorage(MobileSettingKey.messageScale) private var scale = 1.0
    @AppStorage(MobileSettingKey.dmBubbles) private var dmBubbles = true
    @AppStorage(MobileSettingKey.channelBubbles) private var channelBubbles = true
    @AppStorage(MobileSettingKey.compact) private var compact = false
    @AppStorage(MobileSettingKey.swipeToReply) private var swipeToReply = true
    @AppStorage(MobileSettingKey.haptics) private var haptics = true
    @AppStorage(MobileSettingKey.unreadBadges) private var unreadBadges = true
    @AppStorage(MobileSettingKey.showTyping) private var showTyping = true
    @AppStorage(MobileSettingKey.shareTyping) private var shareTyping = true
    @AppStorage(MobileSettingKey.hideInSwitcher) private var hideInSwitcher = true
    @State private var push = PushCoordinator.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                Picker("Theme", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            } header: {
                Text("Theme")
            }

            Section {
                Picker("Message size", selection: $scale) {
                    Text("Small").tag(0.9)
                    Text("Default").tag(1.0)
                    Text("Large").tag(1.12)
                    Text("Larger").tag(1.25)
                }
                Text("Messages look like this at your chosen size.")
                    .messageFont()
                    .foregroundStyle(MobileTheme.secondary)
                Toggle("Chat bubbles in direct messages", isOn: $dmBubbles)
                Toggle("Chat bubbles in channels", isOn: $channelBubbles)
                Toggle("Compact message spacing", isOn: $compact)
            } header: {
                Text("Messages")
            } footer: {
                Text("Message size is in addition to your iPhone text size.")
            }
            .listRowBackground(MobileTheme.surface)

            Section {
                Toggle("Swipe a message to reply", isOn: $swipeToReply)
                Toggle("Haptic feedback", isOn: $haptics)
            } header: {
                Text("Gestures and feedback")
            }
            .listRowBackground(MobileTheme.surface)

            Section {
                pushRow
                Toggle("Unread count badges", isOn: $unreadBadges)
                NavigationLink { muted() } label: {
                    Label("Muted conversations", systemImage: "bell.slash")
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Alerts name the person and place, never the message. Muted conversations stay quiet.")
            }
            .listRowBackground(MobileTheme.surface)

            Section {
                Toggle("Show when teammates are typing", isOn: $showTyping)
                Toggle("Let teammates see when I’m typing", isOn: $shareTyping)
                Toggle("Hide workspace in the app switcher", isOn: $hideInSwitcher)
                if !store.isDemo {
                    NavigationLink { ProfileEditorView(store: store) } label: {
                        Label("Edit profile", systemImage: "person.text.rectangle")
                    }
                }
            } header: {
                Text("Privacy and profile")
            } footer: {
                Text("Hiding the workspace blurs messages when you switch apps or take a screenshot of the switcher.")
            }
            .listRowBackground(MobileTheme.surface)

            Section {
                LabeledContent("Version", value: Self.version)
            }
            .listRowBackground(MobileTheme.surface)
        }
        .tint(MobileTheme.accent)
        .aedrovaGroupedRows()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await push.refresh() }
    }

    @ViewBuilder private var pushRow: some View {
        switch push.status {
        case .denied:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Label("Push is off in iOS Settings", systemImage: "bell.badge.slash")
            }
        case .authorized, .provisional, .ephemeral:
            Label("Push notifications are on", systemImage: "bell.badge.fill")
                .foregroundStyle(MobileTheme.ink)
        default:
            Button { Task { await push.turnOn() } } label: {
                Label("Turn on push notifications", systemImage: "bell.badge")
            }
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

struct ProfileEditorView: View {
    let store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var profile: MobileProfile?
    @State private var failed = false

    var body: some View {
        Group {
            if let profile {
                MobileProfileSetup(api: store.api, profile: profile) { _ in dismiss() }
            } else if failed {
                ContentUnavailableView("Couldn’t load your profile", systemImage: "wifi.slash",
                                       description: Text("Check your connection and try again."))
            } else {
                ProgressView("Loading your profile")
            }
        }
        .task {
            do { profile = try await store.api.myProfile() }
            catch { failed = true }
        }
    }
}
