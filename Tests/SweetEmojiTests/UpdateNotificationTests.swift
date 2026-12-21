import Foundation
import Testing
import UserNotifications
@testable import SweetEmoji

@MainActor
struct UpdateNotificationTests {
    private final class Center: UpdateNotificationCenter {
        weak var delegate: (any UNUserNotificationCenterDelegate)?
        var status = UNAuthorizationStatus.notDetermined
        var permissionRequests: [UNAuthorizationOptions] = []
        var posted: [UNNotificationRequest] = []
        var removed: [String] = []
        var duringRequest: (() -> Void)?

        func authorizationStatus() async -> UNAuthorizationStatus { status }

        func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
            permissionRequests.append(options)
            duringRequest?()
            return true
        }

        func add(_ request: UNNotificationRequest) async throws { posted.append(request) }

        func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
            removed.append(contentsOf: identifiers)
        }
    }

    @Test func oneSilentNotificationPerVersionEvenAcrossLaunches() async throws {
        let suite = "SweetEmojiTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = Center()
        var opened = 0
        let notices = UpdateNotifications(center: center, defaults: defaults) { opened += 1 }
        #expect(center.delegate === notices)
        #expect(center.permissionRequests.isEmpty)
        notices.show(version: "1.2.0")
        notices.show(version: "1.2.0")
        await notices.posting?.value
        #expect(center.permissionRequests == [[.alert]])
        let first = try #require(center.posted.first)
        #expect(first.content.title.contains("1.2.0"))
        #expect(first.content.sound == nil)
        #expect(first.trigger == nil)
        notices.handleResponse(identifier: first.identifier, action: UNNotificationDismissActionIdentifier)
        notices.handleResponse(identifier: "other", action: UNNotificationDefaultActionIdentifier)
        #expect(opened == 0)
        notices.handleResponse(identifier: first.identifier, action: UNNotificationDefaultActionIdentifier)
        #expect(opened == 1)
        notices.clear()
        #expect(center.removed == [first.identifier])

        center.status = .authorized
        let relaunched = UpdateNotifications(center: center, defaults: defaults) {}
        relaunched.show(version: "1.2.0")
        await relaunched.posting?.value
        #expect(center.posted.count == 1)
        relaunched.show(version: "1.3.0")
        await relaunched.posting?.value
        #expect(center.posted.count == 2)
        #expect(center.posted.last?.identifier == first.identifier)
        #expect(center.permissionRequests.count == 1)
    }

    @Test func noDeliveryWhenDeniedOrClearedDuringPermissionPrompt() async throws {
        let suite = "SweetEmojiTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = Center()
        let notices = UpdateNotifications(center: center, defaults: defaults) {}
        center.status = .denied
        notices.show(version: "1.2.0")
        await notices.posting?.value
        #expect(center.permissionRequests.isEmpty)
        #expect(center.posted.isEmpty)

        center.status = .notDetermined
        center.duringRequest = { [weak notices] in notices?.clear() }
        notices.show(version: "1.3.0")
        await notices.posting?.value
        #expect(center.permissionRequests.count == 1)
        #expect(center.posted.isEmpty)
        center.status = .authorized
        notices.show(version: "1.3.0")
        await notices.posting?.value
        #expect(center.posted.count == 1)
    }
}
