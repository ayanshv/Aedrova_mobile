import SwiftUI

struct ChatDestination: Hashable {
    let conversation: Conversation
    var parent: UUID?
    var focus: UUID?
    var sequence: Int64?
}

/// A person's own order for channels and direct messages, kept on this iPhone.
enum ConversationOrder {
    private static func key(_ user: UUID, _ workspace: UUID, _ direct: Bool) -> String {
        "conversation.order.\(user.uuidString).\(workspace.uuidString).\(direct ? "dm" : "channel")"
    }

    static func apply(_ rows: [Conversation], user: UUID, workspace: UUID, direct: Bool) -> [Conversation] {
        let saved = UserDefaults.standard.stringArray(forKey: key(user, workspace, direct)) ?? []
        let position = Dictionary(saved.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.enumerated().sorted { left, right in
            let a = position[left.element.id.uuidString] ?? Int.max
            let b = position[right.element.id.uuidString] ?? Int.max
            return a == b ? left.offset < right.offset : a < b
        }.map(\.element)
    }

    static func save(_ rows: [Conversation], user: UUID, workspace: UUID, direct: Bool) {
        UserDefaults.standard.set(rows.map(\.id.uuidString), forKey: key(user, workspace, direct))
    }
}

struct ConversationList: View {
    enum Panel: String, Identifiable {
        case newMessage, activity, search
        var id: Self { self }
        var title: String {
            switch self {
            case .newMessage: "New message"
            case .activity: "Activity"
            case .search: "Search messages"
            }
        }
    }

    enum Tab: Hashable { case channels, messages, activity, search, you }

    let store: WorkspaceStore
    let user: UUID
    let workspace: Workspace
    let people: [UUID: String]
    var onboardingGoal: MobileOnboardingGoal? = nil
    var didFinishGuide: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @State private var conversations: [Conversation] = []
    @State private var loaded = false
    @State private var loading = false
    @State private var failure: String?
    @State private var panel: Panel?
    @State private var tab: Tab = .channels
    @State private var channelsPath: [ChatDestination] = []
    @State private var messagesPath: [ChatDestination] = []
    @State private var activityPath: [ChatDestination] = []
    @State private var searchPath: [ChatDestination] = []
    @State private var showingAccount = false
    @State private var guideDismissed = false
    @State private var muted: Set<UUID> = []
    @State private var showingTeamInvite = false
    @State private var tourStep: Int?
    @AppStorage(MobileSettingKey.unreadBadges) private var showBadges = true
    @State private var push = PushCoordinator.shared
    @State private var channelOrder: [Conversation] = []
    @State private var directOrder: [Conversation] = []

    private var visibleGuide: MobileOnboardingGoal? { guideDismissed ? nil : onboardingGoal }
    @State private var unread: [UUID: Int] = [:]
    @State private var syncRevision = 0
    @State private var pendingWake: Task<Void, Never>?
    @State private var lastDirectoryRefresh: ContinuousClock.Instant?

    var body: some View {
        TabView(selection: $tab) {
            channelsTab
                .tabItem { Label("Channels", systemImage: "number") }
                .badge(showBadges ? channelUnread : 0)
                .tag(Tab.channels)
            messagesTab
                .tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right") }
                .badge(showBadges ? directUnread : 0)
                .tag(Tab.messages)
            activityTab
                .tabItem { Label("Activity", systemImage: "bell") }
                .tag(Tab.activity)
            searchTab
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(Tab.search)
            youTab
                .tabItem { Label("You", systemImage: "person.crop.circle") }
                .tag(Tab.you)
        }
        .tint(MobileTheme.accent)
        .haptic(.selection, trigger: tab)
        .task {
            if let cached = store.cache.conversations(workspace.id) {
                applyConversations(cached)
            }
            async let refreshed: Void = refreshMuted()
            await load()
            await refreshed
        }
        .task(id: scene) {
            guard scene == .active, !store.isDemo else { return }
            await listenForUpdates()
        }
        .task(id: scene == .active ? syncRevision : -1) {
            guard scene == .active, !store.isDemo else { return }
            if syncRevision > 0 {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            }
            while !Task.isCancelled {
                await refreshUnread()
                let now = ContinuousClock().now
                if lastDirectoryRefresh.map({ $0.duration(to: now) >= .seconds(15) }) ?? true { await load() }
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
        .onDisappear {
            pendingWake?.cancel()
            pendingWake = nil
        }
        .task(id: push.route) { await openPushRoute() }
        .sheet(item: $panel) { section in
            WorkspacePanel(store: store, user: user, workspace: workspace, people: people,
                           panel: section, syncRevision: syncRevision, embedded: false,
                           open: open, openDM: openDM)
        }
        .task {
            guard onboardingGoal != nil, !store.isDemo else { return }
            if (try? await store.api.canInvite(workspace: workspace.id, user: user)) == true,
               !Task.isCancelled, store.user == user {
                showingTeamInvite = true
            }
        }
        .sheet(isPresented: $showingTeamInvite) {
            TeamInviteSheet(api: store.api, workspace: workspace)
        }
        .sheet(isPresented: $showingAccount) { AccountSettingsSheet(store: store) }
        .overlay {
            if let tourStep {
                WorkspaceTour(index: tourStep, show: showTour, finish: finishTour)
            }
        }
        .task {
            // The guide opens by itself the first time this account enters a workspace on this iPhone.
            if !UserDefaults.standard.bool(forKey: TourStep.seenKey(user)) { showTour(0) }
        }
    }

    private func showTour(_ index: Int) {
        tourStep = index
        tab = TourStep.all[index].tab
    }

    private func finishTour() {
        tourStep = nil
        tab = .channels
        UserDefaults.standard.set(true, forKey: TourStep.seenKey(user))
    }

    // MARK: Tabs

    private var channelsTab: some View {
        NavigationStack(path: $channelsPath) {
            conversationList(direct: false)
                .navigationTitle(workspace.name)
                .toolbar(.visible, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: {
                            Label("Workspaces", systemImage: "chevron.backward")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                }
                .navigationDestination(for: ChatDestination.self) { chat($0) }
        }
    }

    private var messagesTab: some View {
        NavigationStack(path: $messagesPath) {
            conversationList(direct: true)
                .navigationTitle("Messages")
                .toolbar(.visible, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { EditButton() }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { panel = .newMessage } label: { Image(systemName: "square.and.pencil") }
                            .accessibilityLabel("New message")
                    }
                }
                .navigationDestination(for: ChatDestination.self) { chat($0) }
        }
    }

    private var activityTab: some View {
        NavigationStack(path: $activityPath) {
            WorkspacePanel(store: store, user: user, workspace: workspace, people: people,
                           panel: .activity, syncRevision: syncRevision, embedded: true,
                           open: open, openDM: openDM)
                .toolbar(.visible, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: ChatDestination.self) { chat($0) }
        }
    }

    private var searchTab: some View {
        NavigationStack(path: $searchPath) {
            WorkspacePanel(store: store, user: user, workspace: workspace, people: people,
                           panel: .search, syncRevision: syncRevision, embedded: true,
                           open: open, openDM: openDM)
                .toolbar(.visible, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: ChatDestination.self) { chat($0) }
        }
    }

    private var youTab: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Text(initials(workspace.name))
                            .font(MobileType.initials(18))
                            .foregroundStyle(MobileTheme.ink)
                            .frame(width: 54, height: 54)
                            .background(MobileTheme.canvas, in: RoundedRectangle(cornerRadius: 16))
                            .aedrovaGlass(RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workspace.name).font(MobileType.workspaceTitle)
                            Text(store.isDemo ? "Local demo" : "Current workspace")
                                .font(.footnote).foregroundStyle(MobileTheme.muted)
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(MobileTheme.surface)
                }
                Section("At a glance") {
                    LabeledContent {
                        Text("\(conversations.filter { !$0.isDirect }.count)")
                    } label: { Label("Channels", systemImage: "number") }
                    LabeledContent {
                        Text("\(conversations.filter { $0.isDirect }.count)")
                    } label: { Label("Direct messages", systemImage: "bubble.left.and.bubble.right") }
                    LabeledContent {
                        Text("\(people.keys.filter { $0 != user }.count)")
                    } label: { Label("Teammates", systemImage: "person.2") }
                    LabeledContent {
                        Text("\(unread.values.reduce(0, +))")
                    } label: { Label("Unread", systemImage: "envelope.badge") }
                }
                .listRowBackground(MobileTheme.surface)
                Section {
                    NavigationLink {
                        AppSettingsView(store: store) { mutedList }
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    NavigationLink {
                        mutedList.navigationTitle("Muted conversations")
                    } label: {
                        LabeledContent {
                            Text("\(muted.count)")
                        } label: { Label("Muted conversations", systemImage: "bell.slash") }
                    }
                    Button { dismiss() } label: {
                        Label("Switch workspace", systemImage: "square.grid.2x2")
                    }
                    if !store.isDemo {
                        Button { showingTeamInvite = true } label: {
                            Label("Invite teammates", systemImage: "person.badge.plus")
                        }
                    }
                    Button { showingAccount = true } label: {
                        Label("Account and privacy", systemImage: "person.crop.circle")
                    }
                }
                .listRowBackground(MobileTheme.surface)
                Section("Help") {
                    Button { showTour(0) } label: {
                        Label("Explore Aedrova", systemImage: "map")
                    }
                    Link(destination: URL(string: "https://aedrova.com/support")!) {
                        Label("Help center", systemImage: "questionmark.circle")
                    }
                    Link(destination: URL(string: "https://aedrova.com/privacy")!) {
                        Label("Privacy policy", systemImage: "hand.raised")
                    }
                    Link(destination: URL(string: "https://aedrova.com/terms")!) {
                        Label("Terms of service", systemImage: "doc.text")
                    }
                    LabeledContent {
                        Text(Self.appVersion)
                    } label: { Label("Version", systemImage: "info.circle") }
                }
                .listRowBackground(MobileTheme.surface)
            }
            .aedrovaGroupedRows()
            .navigationTitle("You")
            .toolbar(.visible, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private var mutedList: some View {
        let rows = conversations.filter { muted.contains($0.id) }
        return List {
            if rows.isEmpty {
                ContentUnavailableView("No muted conversations", systemImage: "bell",
                                       description: Text("Swipe a channel or message left and tap Mute to quiet it."))
                    .listRowBackground(Color.clear)
            } else {
                ForEach(rows) { conversation in
                    HStack {
                        Label(conversation.title(user: user, people: people),
                              systemImage: conversation.isDirect ? "person" : "number")
                        Spacer()
                        Button("Unmute") { toggleMute(conversation, to: false) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .listRowBackground(MobileTheme.surface)
                }
            }
        }
        .aedrovaGroupedRows()
        .navigationTitle("Muted conversations")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    // MARK: Lists

    private func conversationList(direct: Bool) -> some View {
        let rows = orderedRows(direct: direct)
        return List {
            if !direct, let goal = visibleGuide {
                FirstWorkspaceGuide(goal: goal, close: {
                    guideDismissed = true
                    didFinishGuide()
                }) {
                    tab = goal == .catchUp ? .search : .messages
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowSeparator(.hidden)
            }
            if let failure {
                AedrovaState(title: "Couldn’t refresh conversations", detail: failure, symbol: "wifi.slash")
                    .listRowBackground(Color.clear)
                Button("Try again") { Task { await load() } }
                    .buttonStyle(AedrovaTextAction())
                    .listRowBackground(Color.clear)
            } else if !loaded {
                ConversationListSkeleton()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            } else if rows.isEmpty {
                ContentUnavailableView(direct ? "No messages yet" : "No channels yet",
                                       systemImage: direct ? "bubble.left" : "number",
                                       description: Text(direct ? "Tap the compose button to message a teammate."
                                                                : "Channels you can read appear here."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(rows) { conversation in
                        conversationRow(conversation, direct: direct)
                    }
                    .onMove { source, destination in
                        var moved = rows
                        moved.move(fromOffsets: source, toOffset: destination)
                        ConversationOrder.save(moved, user: user, workspace: workspace.id, direct: direct)
                        if direct { directOrder = moved } else { channelOrder = moved }
                    }
                } header: {
                    HStack(spacing: 8) {
                        Text(direct ? "Direct messages" : "Channels")
                            .font(MobileType.label)
                            .foregroundStyle(MobileTheme.secondary)
                        Text("\(rows.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(MobileTheme.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(MobileTheme.control, in: Capsule())
                    }
                    .textCase(nil)
                    .padding(.leading, 12)
                }
            }
        }
        .aedrovaPanelRows()
        .refreshable { await load() }
    }

    private func conversationRow(_ conversation: Conversation, direct: Bool) -> some View {
        let title = conversation.title(user: user, people: people)
        let count = unread[conversation.id, default: 0]
        let isMuted = muted.contains(conversation.id)
        let topic = (conversation.topic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return NavigationLink(value: ChatDestination(conversation: conversation)) {
            HStack(spacing: 14) {
                conversationTile(conversation, title: title, direct: direct)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(count > 0 ? MobileType.headerTitle : MobileType.rowTitle)
                        .foregroundStyle(MobileTheme.ink)
                        .lineLimit(1)
                    if !direct, !topic.isEmpty {
                        Text(topic)
                            .font(.footnote)
                            .foregroundStyle(MobileTheme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if isMuted {
                    Image(systemName: "bell.slash.fill")
                        .font(.caption)
                        .foregroundStyle(MobileTheme.muted)
                        .accessibilityLabel("Muted")
                }
                if count > 0 && !isMuted && showBadges {
                    Text(count > 99 ? "99+" : String(count))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(MobileTheme.accent, in: Capsule())
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 52)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 30, bottom: 4, trailing: 24))
        .listRowBackground(
            RoundedRectangle(cornerRadius: 20)
                .fill(MobileTheme.surface)
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(MobileTheme.line.opacity(0.8), lineWidth: 1))
                .shadow(color: MobileTheme.accent.opacity(0.06), radius: 8, y: 3)
                .padding(.horizontal, 16).padding(.vertical, 2)
        )
        .listRowSeparator(.hidden)
        .accessibilityValue(count > 0 ? "\(count) unread" : "")
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { toggleRead(conversation, markRead: count > 0) } label: {
                Label(count > 0 ? "Read" : "Unread",
                      systemImage: count > 0 ? "envelope.open.fill" : "envelope.badge.fill")
            }
            .tint(MobileTheme.accent)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button { toggleMute(conversation, to: !isMuted) } label: {
                Label(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "bell.fill" : "bell.slash.fill")
            }
            .tint(MobileTheme.secondary)
        }
    }

    @ViewBuilder private func conversationTile(_ conversation: Conversation, title: String, direct: Bool) -> some View {
        if direct {
            Text(initials(title))
                .font(MobileType.initials(15))
                .foregroundStyle(MobileTheme.ink)
                .frame(width: 44, height: 44)
                .background(MobileTheme.canvas, in: Circle())
                .aedrovaGlass(Circle())
        } else {
            Image(systemName: "number")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(MobileTheme.ink)
                .frame(width: 44, height: 44)
                .background(MobileTheme.canvas, in: RoundedRectangle(cornerRadius: 14))
                .aedrovaGlass(RoundedRectangle(cornerRadius: 14))
        }
    }

    private func chat(_ route: ChatDestination) -> some View {
        ChatView(store: store, user: user, workspace: workspace, conversation: route.conversation,
                 people: people, parentID: route.parent, focusID: route.focus, focusSequence: route.sequence,
                 sidebarVisible: false, syncRevision: syncRevision,
                 onboardingGoal: visibleGuide, didRead: { Task { await refreshUnread() } })
            .id(route)
            .toolbar(.hidden, for: .tabBar)
            .toolbar(.visible, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
    }

    private var channelUnread: Int {
        orderedRows(direct: false).filter { !muted.contains($0.id) }.reduce(0) { $0 + unread[$1.id, default: 0] }
    }

    private var directUnread: Int {
        orderedRows(direct: true).filter { !muted.contains($0.id) }.reduce(0) { $0 + unread[$1.id, default: 0] }
    }

    private func orderedRows(direct: Bool) -> [Conversation] {
        let base = direct ? directOrder : channelOrder
        return base.filter { conversation in
            let peer = conversation.dmLow == user ? conversation.dmHigh : conversation.dmLow
            return peer.map { !store.blockedPeople.contains($0) } != false
        }
    }

    private func initials(_ name: String) -> String {
        let value = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first).map(String.init)
            .joined().uppercased()
        return value.isEmpty ? "?" : value
    }

    private func select(_ route: ChatDestination) {
        switch tab {
        case .channels: channelsPath.append(route)
        case .messages: messagesPath.append(route)
        case .activity: activityPath.append(route)
        case .search: searchPath.append(route)
        case .you:
            tab = route.conversation.isDirect ? .messages : .channels
            if route.conversation.isDirect { messagesPath.append(route) } else { channelsPath.append(route) }
        }
    }

    private func applyConversations(_ rows: [Conversation]) {
        conversations = rows
        loaded = true
        channelOrder = ConversationOrder.apply(rows.filter { !$0.isDirect }, user: user,
                                               workspace: workspace.id, direct: false)
        directOrder = ConversationOrder.apply(rows.filter(\.isDirect), user: user,
                                              workspace: workspace.id, direct: true)
    }

    private func openPushRoute() async {
        guard let route = push.route, route.workspace == workspace.id else { return }
        push.route = nil
        try? await open(route.channel, parent: route.parent, focus: route.message, sequence: nil)
    }

    private func toggleMute(_ conversation: Conversation, to value: Bool) {
        let before = muted
        if value { muted.insert(conversation.id) } else { muted.remove(conversation.id) }
        guard !store.isDemo else { return }
        Task {
            do { try await store.api.setConversationMuted(conversation.id, muted: value) }
            catch { if store.user == user { muted = before } }
        }
    }

    private func toggleRead(_ conversation: Conversation, markRead: Bool) {
        let before = unread[conversation.id, default: 0]
        unread[conversation.id] = markRead ? 0 : max(1, before)
        guard !store.isDemo else { return }
        Task {
            do {
                if markRead { try await store.api.markConversationRead(conversation.id) }
                else { try await store.api.markConversationUnread(conversation.id) }
            } catch {
                if store.user == user { unread[conversation.id] = before }
            }
            await refreshUnread()
        }
    }

    private func refreshMuted() async {
        guard !store.isDemo, store.user == user else { return }
        if let value = try? await store.api.mutedConversations(), store.user == user { muted = value }
    }

    private func refreshUnread() async {
        guard !store.isDemo, scene == .active, store.user == user else { return }
        do {
            let counts = try await store.api.unreadCounts()
            try Task.checkCancellation()
            guard store.user == user else { return }
            unread = Dictionary(counts.map { ($0.channelId, $0.unread) }, uniquingKeysWith: { _, new in new })
            push.updateBadge(unread.filter { !muted.contains($0.key) }.values.reduce(0, +))
        } catch {
            if !Task.isCancelled && (error as? WorkspaceError)?.isAccessFailure == true { unread = [:] }
        }
    }

    private func listenForUpdates() async {
        let api = store.api
        var delay = 1
        while !Task.isCancelled && store.user == user {
            let started = ContinuousClock().now
            do {
                let connection = try await api.realtimeConnection(for: user)
                try await RealtimeWakeups.listen(connection, renew: { try await api.realtimeToken(for: user) }) {
                    guard !Task.isCancelled, store.user == user else { return }
                    guard pendingWake == nil else { return }
                    pendingWake = Task {
                        defer { pendingWake = nil }
                        do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                        guard scene == .active, store.user == user else { return }
                        syncRevision += 1
                    }
                }
            } catch {
                if Task.isCancelled || (error as? WorkspaceError)?.isAccessFailure == true { return }
            }
            if started.duration(to: ContinuousClock().now) > .seconds(30) { delay = 1 }
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            delay = min(delay * 2, 30)
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let rows = if store.isDemo { store.demoConversations }
                else { try await store.api.conversations(workspace: workspace.id) }
            try Task.checkCancellation()
            guard store.user == user else { return }
            if !store.isDemo { store.cache.storeConversations(rows, workspace: workspace.id) }
            applyConversations(rows)
            lastDirectoryRefresh = ContinuousClock().now
            failure = nil
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled, store.user == user else { return }
            if (error as? WorkspaceError)?.isAccessFailure == true {
                store.cache.forget(workspace.id)
                conversations = []
                channelsPath = []
                messagesPath = []
            }
            failure = message(for: error)
        }
    }

    private func openDM(_ recipient: UUID) async throws {
        let existing = conversations.first {
            $0.kind == "dm" && (($0.dmLow == user && $0.dmHigh == recipient) ||
                               ($0.dmHigh == user && $0.dmLow == recipient))
        }
        if let existing {
            panel = nil
            select(ChatDestination(conversation: existing))
            return
        }

        let id = if store.isDemo { UUID() }
            else { try await store.api.startDM(workspace: workspace.id, recipient: recipient) }
        try Task.checkCancellation()
        guard store.user == user else { throw WorkspaceError.signIn }
        let conversation = Conversation(id: id, name: "Direct conversation", kind: "dm", dmLow: user, dmHigh: recipient)
        if store.isDemo { store.demoConversations.append(conversation) }
        if !conversations.contains(where: { $0.id == id }) { conversations.append(conversation) }
        panel = nil
        select(ChatDestination(conversation: conversation))
    }

    private func open(_ id: UUID, parent: UUID?, focus: UUID?, sequence: Int64?) async throws {
        if !conversations.contains(where: { $0.id == id }) { await load() }
        guard let conversation = conversations.first(where: { $0.id == id }) else {
            throw WorkspaceError.status(403)
        }
        panel = nil
        select(ChatDestination(conversation: conversation, parent: parent, focus: focus, sequence: sequence))
    }
}

private struct WorkspacePanel: View {
    let store: WorkspaceStore
    let user: UUID
    let workspace: Workspace
    let people: [UUID: String]
    let panel: ConversationList.Panel
    let syncRevision: Int
    let embedded: Bool
    let open: (UUID, UUID?, UUID?, Int64?) async throws -> Void
    let openDM: (UUID) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var entries: [ChatInventory.Entry] = []
    @State private var loading = false
    @State private var opening = false
    @State private var openingPerson: UUID?
    @State private var failure: String?

    var body: some View {
        Group {
            if embedded { listBody } else { NavigationStack { listBody } }
        }
    }

    private var listBody: some View {
            List {
                if let failure { Text(failure).foregroundStyle(.secondary) }
                if opening, let name = teammates.first(where: { $0.key == openingPerson })?.value {
                    Label("Opening your conversation with \(name)…", systemImage: "bubble.left.and.bubble.right")
                        .font(.footnote)
                        .foregroundStyle(MobileTheme.secondary)
                        .listRowBackground(MobileTheme.surface)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                if panel == .newMessage {
                    ForEach(teammates, id: \.key) { person in
                        Button { Task { await startDM(person.key) } } label: {
                            HStack(spacing: 12) {
                                AedrovaInitials(name: person.value)
                                Text(person.value).foregroundStyle(MobileTheme.ink)
                                Spacer()
                                if opening && openingPerson == person.key { ProgressView() }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .disabled(opening)
                        .listRowBackground(MobileTheme.surface)
                        .listRowSeparatorTint(MobileTheme.line)
                    }
                    if teammates.isEmpty {
                        ContentUnavailableView("No teammates yet", systemImage: "person.2",
                                               description: Text("Invite people to this workspace to message them directly."))
                            .listRowBackground(Color.clear)
                    }
                } else {
                    if loading { ProgressView().accessibilityLabel("Updating results") }
                    ForEach(entries) { entry in
                        let unread = entry.notification != nil && entry.seenAt == nil
                        Button { Task { await openEntry(entry) } } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: entry.notification == nil ? "text.bubble"
                                      : entry.notification == "dm" ? "person" : "at")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(MobileTheme.ink)
                                    .frame(width: 44, height: 44)
                                    .background(MobileTheme.canvas, in: Circle())
                                    .aedrovaGlass(Circle())
                                VStack(alignment: .leading, spacing: 3) {
                                    if let kind = entry.notification {
                                        Text(kind == "dm" ? "Direct message" : kind.capitalized)
                                            .font(unread ? MobileType.headerTitle : MobileType.rowTitle)
                                            .foregroundStyle(MobileTheme.ink)
                                    }
                                    Text(ChatView.displayText(entry.body))
                                        .font(.footnote)
                                        .foregroundStyle(entry.notification == nil ? MobileTheme.ink : MobileTheme.muted)
                                        .lineLimit(entry.notification == nil ? 3 : 2)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 8)
                                if unread {
                                    Circle().fill(MobileTheme.ink).frame(width: 8, height: 8)
                                        .padding(.top, 8)
                                        .accessibilityLabel("Unread")
                                }
                            }
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .disabled(opening)
                        .listRowInsets(EdgeInsets(top: 4, leading: 30, bottom: 4, trailing: 24))
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: 20)
                                .fill(MobileTheme.surface)
                                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(MobileTheme.line.opacity(0.8), lineWidth: 1))
                                .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
                                .padding(.horizontal, 16).padding(.vertical, 2)
                        )
                        .listRowSeparator(.hidden)
                    }
                }
            }
            .aedrovaPanelRows()
            .overlay {
                if panel != .newMessage && entries.isEmpty && failure == nil && !loading {
                    emptyState.offset(y: -40).allowsHitTesting(false)
                }
            }
            .navigationTitle(panel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } } }
            .modifier(PanelSearch(enabled: panel != .activity, query: $query))
            .task(id: query) { await load() }
            .onChange(of: syncRevision) { _, _ in
                if panel == .activity { Task { await load() } }
            }
            .refreshable { await load() }
    }

    @ViewBuilder private var emptyState: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if panel == .activity {
            PanelEmptyState(symbol: "bell", title: "You’re all caught up",
                            detail: "Mentions, replies and direct messages for you will show up here.")
        } else if term.isEmpty {
            PanelEmptyState(symbol: "magnifyingglass", title: "Search your workspace",
                            detail: "Find any message across channels and direct messages. Try a name, a keyword or a phrase.")
        } else {
            PanelEmptyState(symbol: "text.magnifyingglass", title: "No messages found",
                            detail: "Nothing matches “\(term)”. Check the spelling or try a broader word.")
        }
    }

    private var teammates: [(key: UUID, value: String)] {
        people.filter {
            $0.key != user && !store.blockedPeople.contains($0.key)
                && (query.isEmpty || $0.value.localizedCaseInsensitiveContains(query))
        }
            .sorted { ($0.value.localizedLowercase, $0.key.uuidString) < ($1.value.localizedLowercase, $1.key.uuidString) }
    }

    private func startDM(_ recipient: UUID) async {
        guard !opening else { return }
        opening = true
        openingPerson = recipient
        failure = nil
        defer { opening = false; openingPerson = nil }
        do { try await openDM(recipient) }
        catch { failure = message(for: error) }
    }

    private func load() async {
        guard panel != .newMessage else { return }
        failure = nil
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard panel == .activity || !term.isEmpty else {
            entries = []
            loading = false
            return
        }
        if panel == .search && !store.isDemo {
            entries = store.cache.search(term, workspace: workspace.id).filter(isVisible)
        }
        loading = true
        do {
            let matches: [ChatInventory.Entry]
            if store.isDemo {
                matches = store.demoConversations.flatMap { conversation in
                    Demo.rootRows(conversation, store: store).filter {
                        !$0.agent && (panel == .activity ? conversation.isDirect : $0.body.localizedCaseInsensitiveContains(term))
                    }.map { row in
                        .init(id: row.id, channelId: conversation.id, parentId: nil, body: row.body,
                              notification: panel == .activity ? "dm" : nil, seenAt: nil)
                    }
                }
            } else {
                if panel == .search { try await Task.sleep(for: .milliseconds(250)) }
                matches = try await store.api.inventory(workspace: workspace.id,
                    section: panel == .activity ? "activity" : "search", query: term).messages
            }
            try Task.checkCancellation()
            guard store.user == user else { return }
            entries = matches.filter(isVisible)
            loading = false
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled, store.user == user else { return }
            if (error as? WorkspaceError)?.isAccessFailure == true {
                store.cache.forget(workspace.id)
                entries = []
            }
            failure = message(for: error)
            loading = false
        }
    }

    private func isVisible(_ entry: ChatInventory.Entry) -> Bool {
        entry.senderId.map { !store.blockedPeople.contains($0) } ?? true
    }

    private func openEntry(_ entry: ChatInventory.Entry) async {
        guard !opening else { return }
        opening = true
        defer { opening = false }
        do {
            try await open(entry.channelId, entry.parentId, entry.id, entry.sequence)
            if panel == .activity && !store.isDemo && entry.seenAt == nil {
                Task { try? await store.api.markSeen(entry) }
            }
        } catch { failure = message(for: error) }
    }
}

private struct PanelSearch: ViewModifier {
    let enabled: Bool
    @Binding var query: String
    func body(content: Content) -> some View {
        if enabled { content.searchable(text: $query, prompt: "Search") } else { content }
    }
}
