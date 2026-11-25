import SwiftUI
import UIKit
import UserNotifications

/// Where a tapped notification should take the person.
struct PushRoute: Equatable, Hashable, Sendable {
    let workspace: UUID
    let channel: UUID
    let message: UUID?
    let parent: UUID?

    init?(userInfo: [AnyHashable: Any]) {
        guard let workspace = (userInfo["workspace"] as? String).flatMap(UUID.init(uuidString:)),
              let channel = (userInfo["channel"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        self.workspace = workspace
        self.channel = channel
        self.message = (userInfo["message"] as? String).flatMap(UUID.init(uuidString:))
        self.parent = (userInfo["parent"] as? String).flatMap(UUID.init(uuidString:))
    }
}

/// Keeps push permission, the device token and the tapped-notification route in one place.
@MainActor @Observable
final class PushCoordinator {
    static let shared = PushCoordinator()

    private(set) var status: UNAuthorizationStatus = .notDetermined
    private(set) var deviceToken: String?
    var route: PushRoute?

    var isOn: Bool { status == .authorized || status == .provisional || status == .ephemeral }

    /// The environment the app's signing profile registers with Apple.
    static var environment: String {
        #if DEBUG
        "development"
        #else
        "production"
        #endif
    }

    func refresh() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        status = settings.authorizationStatus
        if isOn { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// Asks permission the first time. The system only shows its prompt once.
    func turnOn() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
        await refresh()
    }

    func received(token: Data) {
        deviceToken = token.map { String(format: "%02x", $0) }.joined()
    }

    func clearToken() { deviceToken = nil }

    func updateBadge(_ count: Int) {
        guard isOn else { return }
        UNUserNotificationCenter.current().setBadgeCount(max(0, count)) { _ in }
    }
}

final class AedrovaAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushCoordinator.shared.received(token: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let route = PushRoute(userInfo: response.notification.request.content.userInfo)
        Task { @MainActor in
            if let route { PushCoordinator.shared.route = route }
            completionHandler()
        }
    }
}
