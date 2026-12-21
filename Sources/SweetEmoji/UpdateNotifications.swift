import Foundation
import UserNotifications

@MainActor
protocol UpdateNotificationCenter: AnyObject {
    var delegate: (any UNUserNotificationCenterDelegate)? { get set }
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: UpdateNotificationCenter {
    func authorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }
}

@MainActor
final class UpdateNotifications: NSObject, UNUserNotificationCenterDelegate {
    private nonisolated static let identifier = "SweetEmoji.update"
    private static let lastVersionKey = "lastNotifiedUpdateVersion"
    private let center: any UpdateNotificationCenter
    private let defaults: UserDefaults
    private let onOpen: @MainActor () -> Void
    private var version: String?
    private(set) var posting: Task<Void, Never>?

    init(center: any UpdateNotificationCenter = UNUserNotificationCenter.current(),
         defaults: UserDefaults = .standard, onOpen: @escaping @MainActor () -> Void) {
        self.center = center
        self.defaults = defaults
        self.onOpen = onOpen
        super.init()
        center.delegate = self
    }

    func show(version: String) {
        guard !version.isEmpty, self.version != version else { return }
        posting?.cancel()
        self.version = version
        guard defaults.string(forKey: Self.lastVersionKey) != version else { return }
        posting = Task {
            guard !Task.isCancelled else { return }
            let status = await center.authorizationStatus()
            guard !Task.isCancelled else { return }
            switch status {
            case .notDetermined:
                guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            case .authorized, .provisional: break
            default: return
            }
            // Sparkle may have taken over while the system permission prompt was open.
            guard !Task.isCancelled else { return }
            let content = UNMutableNotificationContent()
            content.title = "SweetEmoji \(version) is available"
            content.body = "Click to review the update."
            let request = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil)
            do {
                try await center.add(request)
                if !Task.isCancelled {
                    defaults.set(version, forKey: Self.lastVersionKey)
                } else if self.version == nil {
                    center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
                }
            } catch {
                // The menu bar reminder remains available if macOS declines delivery.
            }
        }
    }

    func clear() {
        posting?.cancel()
        posting = nil
        version = nil
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.identifier == Self.identifier ? [.banner, .list] : []
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse) async {
        await handleResponse(identifier: response.notification.request.identifier, action: response.actionIdentifier)
    }

    func handleResponse(identifier: String, action: String) {
        guard identifier == Self.identifier, action == UNNotificationDefaultActionIdentifier else { return }
        onOpen()
    }
}
