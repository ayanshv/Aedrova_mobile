import AuthenticationServices
import SwiftUI
import UIKit

@main
struct AedrovaApp: App {
    @UIApplicationDelegateAdaptor(AedrovaAppDelegate.self) private var appDelegate
    @State private var store = WorkspaceStore()
    @State private var push = PushCoordinator.shared
    @AppStorage(MobileSettingKey.appearance) private var appearance = "system"
    @AppStorage(MobileSettingKey.hideInSwitcher) private var hideInSwitcher = true

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if let user = store.user {
                    MobileProfileGate(store: store) {
                        WorkspaceList(store: store, user: user)
                    }
                } else {
                    SignInView(store: store)
                }
            }
            .id(store.user)
            .task(id: PushSync(user: store.user, token: push.deviceToken, demo: store.isDemo)) {
                guard let _ = store.user, !store.isDemo else { return }
                await push.refresh()
                if let token = push.deviceToken { try? await store.api.registerPushDevice(token: token) }
            }
            .overlay { LaunchCover() }
            .tint(MobileTheme.accent)
            .onAppear { applyMobileAppearance(appearance) }
            .onChange(of: appearance) { _, value in applyMobileAppearance(value) }
            .background {
                if store.user != nil && hideInSwitcher { WorkspacePrivacyCover() }
            }
        }
    }
}

private struct PushSync: Equatable {
    let user: UUID?
    let token: String?
    let demo: Bool
}

/// Repeats the launch screen for a moment, then lets the app settle in underneath it.
private struct LaunchCover: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true
    @State private var lifted = false

    var body: some View {
        if visible {
            ZStack {
                Color("LaunchBackground").ignoresSafeArea()
                Image("LaunchMark")
                    .scaleEffect(lifted && !reduceMotion ? 1.12 : 1)
            }
            .opacity(lifted ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 260))
                withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.38)) { lifted = true }
                try? await Task.sleep(for: .milliseconds(450))
                visible = false
            }
        }
    }
}

private struct WorkspacePrivacyCover: UIViewRepresentable {
    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {}

    static func dismantleUIView(_ view: Anchor, coordinator: ()) {
        view.stopCovering()
    }

    final class Anchor: UIView {
        private var cover: UIView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            stopCovering()
            guard let scene = window?.windowScene else { return }
            let notifications = NotificationCenter.default
            notifications.addObserver(self, selector: #selector(showCover),
                                      name: UIScene.willDeactivateNotification, object: scene)
            notifications.addObserver(self, selector: #selector(hideCover),
                                      name: UIScene.didActivateNotification, object: scene)
            if scene.activationState != .foregroundActive { showCover() }
        }

        func stopCovering() {
            NotificationCenter.default.removeObserver(self)
            hideCover()
        }

        @objc private func showCover() {
            guard cover == nil, let window else { return }
            let shield = UIView(frame: window.bounds)
            shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            shield.backgroundColor = .systemBackground
            shield.accessibilityViewIsModal = true
            let logo = UIImageView(image: UIImage(named: "Brand"))
            logo.contentMode = .scaleAspectFit
            logo.translatesAutoresizingMaskIntoConstraints = false
            shield.addSubview(logo)
            NSLayoutConstraint.activate([
                logo.widthAnchor.constraint(equalToConstant: 52),
                logo.heightAnchor.constraint(equalTo: logo.widthAnchor),
                logo.centerXAnchor.constraint(equalTo: shield.centerXAnchor),
                logo.centerYAnchor.constraint(equalTo: shield.centerYAnchor)
            ])
            window.addSubview(shield)
            cover = shield
        }

        @objc private func hideCover() {
            cover?.removeFromSuperview()
            cover = nil
        }
    }
}

@MainActor @Observable
final class WorkspaceStore {
    let api: WorkspaceAPI
    private let workspacePreference: WorkspacePreference?
    @ObservationIgnored private(set) var cache = WorkspaceCache()
    var user: UUID?
    var blockedPeople: Set<UUID> = []
    var knownChatNames: [UUID: String] = [:]

    func refreshChatBlocks() async throws {
        guard let account = user, !isDemo else { return }
        let blocks = try await api.chatBlocks()
        guard user == account else { return }
        blockedPeople = Set(blocks.map(\.userId))
        for block in blocks { knownChatNames[block.userId] = block.displayName }
    }

    func setChatBlock(_ person: UUID, workspace: UUID?, name: String? = nil, blocked: Bool) async throws {
        let account = user
        try await api.setChatBlock(person, workspace: workspace, blocked: blocked)
        guard let account, user == account else { return }
        if let name { knownChatNames[person] = name }
        if blocked { blockedPeople.insert(person) }
        else { blockedPeople.remove(person) }
    }
    var notice: String?
    var signingIn = false
    /// True after sign-in when the account's email is not on the invited-beta list.
    var betaBlocked = false
    private(set) var signingOut = false
    var isDemo = false
    var onboardingGoals: [UUID: MobileOnboardingGoal] = [:]
    var composerDrafts: [ChatScope: ChatView.ComposerDraft] = [:]
    var activeSends: Set<ChatScope> = []
    var failedSends: [ChatScope: ChatView.FailedSend] = [:]
    var outgoingMessages: [ChatScope: [UUID: ChatView.Row]] = [:]
    @ObservationIgnored private var profilePhotos: [String: UIImage] = [:]
    var demoMessages: [UUID: [ChatView.Row]] = [:]
    var demoConversations = Demo.conversations

    init(configuration: WorkspaceAPI.Configuration? = .current(), preferences: UserDefaults = .standard) {
        api = WorkspaceAPI(configuration: configuration)
        workspacePreference = configuration.map {
            WorkspacePreference(origin: $0.url, defaults: preferences)
        }
    }

    func resumeWorkspace(in available: [Workspace], for account: UUID) -> Workspace? {
        guard !isDemo, user == account else { return nil }
        return workspacePreference?.restore(available: available, account: account)
    }

    func rememberWorkspace(_ workspace: Workspace, for account: UUID) {
        guard !isDemo, user == account else { return }
        workspacePreference?.save(workspace, account: account)
    }

    func needsOnboarding(_ workspace: Workspace, for account: UUID) -> Bool {
        guard user == account else { return false }
        return isDemo || workspacePreference?.hasOnboarded(workspace, account: account) == false
    }

    func finishOnboarding(_ workspace: Workspace, goal: MobileOnboardingGoal, for account: UUID) {
        guard user == account else { return }
        onboardingGoals[workspace.id] = goal
        if !isDemo { workspacePreference?.markOnboarded(workspace, account: account) }
    }

    func profilePhoto(_ path: String) async -> UIImage? {
        if let cached = profilePhotos[path] { return cached }
        let account = user
        guard let data = try? await api.profilePhoto(path: path), user == account,
              !Task.isCancelled, let image = UIImage(data: data) else { return nil }
        if profilePhotos.count >= 64, let oldest = profilePhotos.keys.first { profilePhotos.removeValue(forKey: oldest) }
        profilePhotos[path] = image
        return image
    }

    func signIn(_ provider: String, using browser: WebAuthenticationSession) async {
        guard !signingIn, !signingOut else { return }
        signingIn = true
        notice = nil
        betaBlocked = false
        defer { signingIn = false }
        do {
            let request = try await api.authorization(provider: provider)
            let callback = try await browser.authenticate(using: request.url,
                                                          callbackURLScheme: WorkspaceAPI.callback.scheme!)
            let account = try await api.exchange(callback, verifier: request.verifier, provider: provider)
            let access = await api.betaAccess()
            if access.gate && !access.allowed {
                // Turn the account away before the app loads anything for it.
                _ = await api.beginSignOut()
                betaBlocked = true
            } else {
                user = account
            }
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch let error as WorkspaceError {
            notice = error.message
        } catch {
            notice = "Couldn’t finish signing in. Try again."
        }
    }

    func signOut() {
        guard user != nil, !signingOut else { return }
        blockedPeople.removeAll()
        knownChatNames.removeAll()
        user = nil
        cache = WorkspaceCache()
        onboardingGoals.removeAll()
        composerDrafts.removeAll()
        activeSends.removeAll()
        failedSends.removeAll()
        outgoingMessages.removeAll()
        profilePhotos.removeAll()
        notice = nil
        if isDemo {
            isDemo = false
            demoMessages = [:]
            demoConversations = Demo.conversations
            return
        }
        signingOut = true
        Task {
            let revocation = await api.beginSignOut(pushToken: PushCoordinator.shared.deviceToken)
            signingOut = false
            do {
                try await revocation?.value
            } catch {
                if user == nil, !signingIn {
                    notice = "Signed out on this iPhone. The server session couldn’t be ended."
                }
            }
        }
    }

    #if DEBUG
    func openDemo() {
        isDemo = true
        user = Demo.user
    }
    #endif
}

private struct SignInView: View {
    @Environment(\.webAuthenticationSession) private var browser
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var brandVisible = false
    let store: WorkspaceStore

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                loginContent
                    .frame(minHeight: geometry.size.height)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .aedrovaScreen()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                brandVisible = true
            }
        }
    }

    private var loginContent: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            VStack(spacing: 0) {
                Image("AedrovaMark")
                    .resizable().scaledToFit()
                    .frame(width: 80, height: 80)
                    .accessibilityHidden(true)
                Image("AedrovaWordmark")
                    .resizable().scaledToFit()
                    .foregroundStyle(.primary)
                    .frame(width: 214)
                    .padding(.top, 16)
                    .accessibilityLabel("Aedrova")
                    .accessibilityAddTraits(.isHeader)
                Text("Your team, plus Agents")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
            .opacity(brandVisible || reduceMotion ? 1 : 0)
            Spacer(minLength: 28)
            if store.betaBlocked { BetaListNotice().padding(.bottom, 20) }
            VStack(spacing: 12) {
                Button { Task { await store.signIn("google", using: browser) } } label: {
                    HStack(spacing: 10) {
                        Image("GoogleSignIn")
                            .resizable().scaledToFit()
                            .frame(width: 17, height: 17)
                            .frame(width: 24, height: 24)
                            .background(.white, in: RoundedRectangle(cornerRadius: 5))
                            .accessibilityHidden(true)
                        Text("Continue with Google").fontWeight(.semibold)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                }
                .aedrovaPrimaryButton()
                Button { Task { await store.signIn("apple", using: browser) } } label: {
                    Label("Sign in with Apple", systemImage: "apple.logo")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Color(uiColor: .systemBackground))
                }
                .aedrovaPrimaryButton()
                .tint(.primary)
                if store.signingIn { ProgressView().accessibilityLabel("Signing in") }
                if let notice = store.notice {
                    Text(notice).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .controlSize(.large)
            .disabled(store.signingIn || store.signingOut)
            .haptic(.impact(weight: .light), trigger: store.signingIn) { _, started in started }
            #if DEBUG
            Button("Open local demo", action: store.openDemo)
                .font(.footnote).foregroundStyle(.secondary).padding(.top, 36)
                .disabled(store.signingIn || store.signingOut)
            #endif
        }
        .frame(maxWidth: 400)
        .padding(28)
        .safeAreaPadding(.bottom, 12)
    }
}

/// Shown on the sign-in screen when the account is signed in but its email is not on the invited-beta list.
private struct BetaListNotice: View {
    var body: some View {
        VStack(spacing: 8) {
            AedrovaGlyph(symbol: "lock", size: 44)
            Text("Not on the list yet").font(.headline)
            Text("Aedrova is in a private beta, and this email isn’t on the list. Ask the team to add you, then sign in again. If you used Hide My Email, sign in with Google or another email instead.")
                .font(.footnote)
                .foregroundStyle(MobileTheme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct WorkspaceList: View {
    let store: WorkspaceStore
    let user: UUID
    @State private var workspaces: [Workspace] = []
    @State private var people: [Person] = []
    @State private var loaded = false
    @State private var loading = false
    @State private var didAttemptResume = false
    @State private var openedWorkspace: Workspace?
    @State private var showingAccount = false
    @State private var error: String?
    @State private var setup: WorkspaceSetup?
    @State private var justOnboarded: UUID?
    @State private var onboardingWorkspace: Workspace?
    @State private var onboardingSelection: (Workspace, MobileOnboardingGoal)?
    @AppStorage("aedrova.askedNotifications") private var askedNotifications = false
    @State private var askingNotifications = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(MobileTheme.secondary)
                    Text("Your workspaces")
                        .font(MobileType.screenTitle)
                        .accessibilityAddTraits(.isHeader)
                    if loaded && !workspaces.isEmpty {
                        Text(workspaces.count == 1 ? "1 workspace" : "\(workspaces.count) workspaces")
                            .font(.footnote)
                            .foregroundStyle(MobileTheme.muted)
                    }
                }
                .padding(.bottom, 8)

                if let error {
                    AedrovaState(title: "Couldn’t load workspaces", detail: error, symbol: "wifi.slash")
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(AedrovaTextAction())
                } else if !loaded {
                    WorkspaceListSkeleton().padding(.vertical, 6)
                } else if workspaces.isEmpty {
                    WorkspaceSetupEntry { setup = $0 }
                }

                let ordered = orderedWorkspaces
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, workspace in
                    if index == 0 {
                        WorkspaceHeroCard(workspace: workspace,
                                          lastOpened: WorkspaceHistory.opened(workspace.id, user: user)) {
                            openWorkspace(workspace)
                        }
                        .cardEntrance(0)
                        if ordered.count > 1 {
                            Text("Other workspaces")
                                .font(MobileType.label)
                                .foregroundStyle(MobileTheme.muted)
                                .padding(.top, 10)
                                .accessibilityAddTraits(.isHeader)
                        }
                    } else {
                        WorkspaceRowCard(workspace: workspace,
                                         lastOpened: WorkspaceHistory.opened(workspace.id, user: user)) {
                            openWorkspace(workspace)
                        }
                        .cardEntrance(index)
                    }
                }

                if loaded && error == nil && !workspaces.isEmpty && !store.isDemo {
                    Button { setup = .choose } label: {
                        Label("Create or join a workspace", systemImage: "plus")
                            .font(MobileType.rowTitle)
                            .foregroundStyle(MobileTheme.link)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .overlay(RoundedRectangle(cornerRadius: 18)
                                .strokeBorder(MobileTheme.line, style: StrokeStyle(lineWidth: 1.2, dash: [5, 5])))
                            .contentShape(.rect)
                    }
                    .buttonStyle(AedrovaPressStyle())
                    .padding(.top, 6)
                    .cardEntrance(ordered.count)
                }
            }
            .frame(maxWidth: 540)
            .padding(.horizontal, 20)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .navigationTitle("Workspaces")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { AedrovaLockup() }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if loaded && error == nil && !workspaces.isEmpty && !store.isDemo {
                    Button { setup = .choose } label: {
                        Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Create or join a workspace")
                }
                Button { showingAccount = true } label: {
                    Image(systemName: "person.crop.circle")
                        .foregroundStyle(MobileTheme.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Account")
            }
        }
        .foregroundStyle(MobileTheme.ink)
        .background { WorkspaceAmbience() }
        .toolbarBackground(.hidden, for: .navigationBar)
        .haptic(.impact(weight: .light), trigger: openedWorkspace)
        .onChange(of: PushCoordinator.shared.route) { _, route in openForPush(route) }
        .onChange(of: loaded) { _, _ in openForPush(PushCoordinator.shared.route) }
        .refreshable { await load() }
        .task { await load() }
        .sheet(isPresented: $showingAccount) { AccountSettingsSheet(store: store) }
        .sheet(isPresented: $askingNotifications) {
            NotificationsAsk { askedNotifications = true; askingNotifications = false }
                .presentationDetents([.medium, .large])
        }
        .task(id: loaded) { await askForNotificationsOnce() }
        .sheet(item: $setup, onDismiss: openOnboardedWorkspace) { step in
            WorkspaceSetupSheet(api: store.api, knownWorkspaces: Set(workspaces.map(\.id)),
                                didLoad: { workspaces = $0; loaded = true; error = nil },
                                didOpen: { justOnboarded = $0.id }, step: step)
        }
        .sheet(item: $onboardingWorkspace, onDismiss: finishGoalSelection) { workspace in
            MobileGoalSheet(workspace: workspace) { goal in
                onboardingSelection = (workspace, goal)
                onboardingWorkspace = nil
            }
            .interactiveDismissDisabled()
        }
        .fullScreenCover(item: $openedWorkspace) { workspace in
            ConversationList(store: store, user: user, workspace: workspace,
                             people: workspacePeople(workspace),
                             onboardingGoal: store.onboardingGoals[workspace.id],
                             didFinishGuide: { store.onboardingGoals[workspace.id] = nil })
        }
    }

    private func openForPush(_ route: PushRoute?) {
        guard let route, openedWorkspace == nil, store.user == user,
              let workspace = workspaces.first(where: { $0.id == route.workspace }) else { return }
        openWorkspace(workspace)
    }

    private var orderedWorkspaces: [Workspace] {
        workspaces.sorted { left, right in
            let a = WorkspaceHistory.opened(left.id, user: user) ?? .distantPast
            let b = WorkspaceHistory.opened(right.id, user: user) ?? .distantPast
            return a == b ? left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending : a > b
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Welcome back"
        }
    }

    private func openOnboardedWorkspace() {
        guard store.user == user, let workspaceID = justOnboarded,
              let workspace = workspaces.first(where: { $0.id == workspaceID }) else { return }
        justOnboarded = nil
        openWorkspace(workspace)
        Task {
            if let members = try? await store.api.directory(), store.user == user {
                people = members
            }
        }
    }

    private func openWorkspace(_ workspace: Workspace) {
        guard store.user == user else { return }
        WorkspaceHistory.markOpened(workspace.id, user: user)
        didAttemptResume = true
        if store.needsOnboarding(workspace, for: user) {
            onboardingWorkspace = workspace
        } else {
            enterWorkspace(workspace)
        }
    }

    /// People who signed in before the ask existed get it once, here, when nothing else is open.
    private func askForNotificationsOnce() async {
        guard loaded, !store.isDemo, !askedNotifications, onboardingWorkspace == nil, setup == nil else { return }
        await PushCoordinator.shared.refresh()
        if PushCoordinator.shared.status == .notDetermined { askingNotifications = true } else { askedNotifications = true }
    }

    private func finishGoalSelection() {
        guard let (workspace, goal) = onboardingSelection else { return }
        onboardingSelection = nil
        guard store.user == user, workspaces.contains(where: { $0.id == workspace.id }) else { return }
        store.finishOnboarding(workspace, goal: goal, for: user)
        enterWorkspace(workspace)
    }

    private func enterWorkspace(_ workspace: Workspace) {
        store.rememberWorkspace(workspace, for: user)
        openedWorkspace = workspace
    }

    private func workspacePeople(_ workspace: Workspace) -> [UUID: String] {
        Dictionary(people.lazy.filter { $0.workspaceId == workspace.id }
            .map { ($0.userId, $0.displayName) }, uniquingKeysWith: { first, _ in first })
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            if store.isDemo {
                workspaces = [Demo.workspace]
                people = Demo.people
            } else {
                async let workspaceRows = store.api.workspaces()
                async let directory = store.api.directory()
                let rows = try await workspaceRows
                try Task.checkCancellation()
                guard store.user == user else { return }
                workspaces = rows
                loaded = true
                error = nil
                if !didAttemptResume {
                    didAttemptResume = true
                    openedWorkspace = store.resumeWorkspace(in: rows, for: user)
                }
                if let members = try? await directory, !Task.isCancelled, store.user == user {
                    people = members
                }
            }
            error = nil
            loaded = true
        } catch is CancellationError {
        } catch let failure {
            guard !Task.isCancelled, store.user == user else { return }
            workspaces = []
            people = []
            error = message(for: failure)
        }
    }
}

func message(for error: Error) -> String {
    (error as? WorkspaceError)?.message ?? "Couldn’t reach Aedrova. Try again."
}
