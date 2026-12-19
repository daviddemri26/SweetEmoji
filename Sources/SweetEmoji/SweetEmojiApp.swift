import AppKit
import ServiceManagement
import OSLog

@main
@MainActor
struct SweetEmojiApp {
    static let name = "SweetEmoji"

    static func menuBarIcon() -> NSImage {
        let icon = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            let outline = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.7, dy: 1.7))
            outline.lineWidth = 1.4
            outline.stroke()

            for x in [5, 11] {
                NSBezierPath(ovalIn: NSRect(x: x, y: 10, width: 2, height: 2)).fill()
            }

            let smile = NSBezierPath()
            smile.lineWidth = 1.4
            smile.lineCapStyle = .round
            smile.move(to: NSPoint(x: 5.8, y: 7.5))
            smile.curve(to: NSPoint(x: 12.2, y: 7.5),
                        controlPoint1: NSPoint(x: 7.2, y: 4.4),
                        controlPoint2: NSPoint(x: 10.8, y: 4.4))
            smile.stroke()
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = name
        return icon
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let service = SMAppService.mainApp
    private let insertion = Insertion()
    private let log = Logger(subsystem: "com.daviddemri.SweetEmoji", category: "App")
    private lazy var hotKey = HotKey { [weak self] in self?.palette?.toggle() }
    private var palette: Palette?
    private var status: NSStatusItem?
    private let showItem = NSMenuItem()
    private let launchItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let catalog = try Catalog.load()
            palette = Palette(catalog: catalog, insertion: insertion)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "\(SweetEmojiApp.name) couldn’t load its catalog."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        buildMenu()
        let registered = hotKey.register()
        configureFirstLaunch()
        log.info("Ready. Shortcut registered: \(registered). Login item: \(self.service.status.rawValue). Insertion: \(self.insertion.canPost).")
        if !registered { hotKey.showRecorder() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { palette?.present() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey.unregister()
        insertion.cancel()
    }

    private func buildMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = SweetEmojiApp.menuBarIcon()
        item.button?.toolTip = SweetEmojiApp.name
        let menu = NSMenu()
        menu.delegate = self
        showItem.action = #selector(showPalette)
        menu.addItem(showItem)
        menu.addItem(withTitle: "Change Shortcut…", action: #selector(changeShortcut), keyEquivalent: "")
        menu.addItem(.separator())
        launchItem.title = "Launch at Login"
        launchItem.action = #selector(toggleLogin)
        menu.addItem(launchItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(SweetEmojiApp.name)", action: #selector(quit), keyEquivalent: "q")
        for entry in menu.items where !entry.isSeparatorItem { entry.target = self }
        menuNeedsUpdate(menu)
        item.menu = menu
        status = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        showItem.title = "Show \(SweetEmojiApp.name)" + (hotKey.isRegistered ? "      " + hotKey.displayString : "")
        switch service.status {
        case .enabled: launchItem.state = .on
        case .requiresApproval: launchItem.state = .mixed
        default: launchItem.state = .off
        }
    }

    @objc private func showPalette() { palette?.present() }
    @objc private func changeShortcut() { palette?.dismiss(); hotKey.showRecorder() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func configureFirstLaunch() {
        // Never register an Xcode or command-line build as a login item.
        guard Bundle.main.bundleURL.path == "/Applications/\(SweetEmojiApp.name).app" else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "didConfigureLogin") else { return }
        // A fresh installation may have no record at all until its first registration.
        if service.status == .notRegistered || service.status == .notFound { setLogin(true) }
        if service.status == .enabled || service.status == .requiresApproval {
            defaults.set(true, forKey: "didConfigureLogin")
        }
    }

    @objc private func toggleLogin() {
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        } else {
            setLogin(service.status != .enabled)
        }
    }

    private func setLogin(_ enable: Bool) {
        do {
            if enable { try service.register() } else { try service.unregister() }
        } catch {
            if enable && (service.status == .enabled || service.status == .requiresApproval) { return }
            log.error("Login item change failed: \(error.localizedDescription, privacy: .public)")
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn’t update Launch at Login."
            alert.runModal()
        }
    }
}
