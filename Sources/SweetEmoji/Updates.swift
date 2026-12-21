import AppKit
import Sparkle

@MainActor
protocol UpdatePreferences: AnyObject {
    var automaticallyChecksForUpdates: Bool { get set }
    var automaticallyDownloadsUpdates: Bool { get set }
    var allowsAutomaticUpdates: Bool { get }
    var canCheckForUpdates: Bool { get }
    func checkForUpdates()
}

extension SPUUpdater: UpdatePreferences {}

@MainActor
final class Updates: NSObject, @MainActor SPUStandardUserDriverDelegate, @MainActor SPUUpdaterDelegate {
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self
    )
    var updater: SPUUpdater { controller.updater }
    private var notifications: UpdateNotifications?
    private var availability: NSKeyValueObservation?
    private var openWhenReady = false
    private var installsOnQuit = false
    private weak var button: NSButton?
    private(set) var availableVersion: String?
    var onChange: (() -> Void)?

    init?(isLocalTest: Bool = SweetEmojiApp.isLocalTest,
          publicKey: String? = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String) {
        guard !isLocalTest, let publicKey, Data(base64Encoded: publicKey)?.count == 32 else { return nil }
    }

    // Install the delegate before launch finishes so a notification can reopen the app.
    func prepareNotifications() {
        notifications = UpdateNotifications { [weak self] in
            self?.openWhenReady = true
            self?.openPendingUpdate()
        }
    }

    func start(button: NSButton?) {
        self.button = button
        availability = updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
            Task { @MainActor in
                self?.openPendingUpdate()
                self?.onChange?()
            }
        }
        controller.startUpdater()
        openPendingUpdate()
    }

    private func openPendingUpdate() {
        guard openWhenReady, availability != nil, updater.canCheckForUpdates else { return }
        openWhenReady = false
        updater.checkForUpdates()
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    // A silent download bypasses Sparkle's scheduled update alert.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        installsOnQuit = true
        showReminder(version: item.displayVersionString)
        return false // Let Sparkle manage installation and future checks.
    }

    func willQuit() {
        if installsOnQuit { notifications?.clear() }
    }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Even at login, never take focus away from the app the user is typing in.
        return button == nil
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        if !handleShowingUpdate { showReminder(version: update.displayVersionString) }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        showReminder(version: nil)
    }

    func standardUserDriverWillFinishUpdateSession() {
        showReminder(version: nil)
    }

    private func showReminder(version: String?) {
        availableVersion = version
        button?.toolTip = version.map { "SweetEmoji \($0) available — Right-click for Settings" } ?? SweetEmojiApp.name
        if let button { SweetEmojiApp.setStatusIcon(on: button, updateAvailable: version != nil) }
        if let version { notifications?.show(version: version) }
        else { notifications?.clear() }
        onChange?()
    }
}
