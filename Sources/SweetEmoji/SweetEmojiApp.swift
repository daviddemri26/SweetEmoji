import AppKit
import ServiceManagement
import OSLog

@main
@MainActor
struct SweetEmojiApp {
    static let name = "SweetEmoji"
    nonisolated static let isLocalTest = Bundle.main.object(forInfoDictionaryKey: "SweetEmojiLocalTest") as? Bool == true

    static func setStatusIcon(on button: NSButton, updateAvailable: Bool) {
        button.image = menuBarIcon(updateAvailable: updateAvailable)
        // AppKit tints the template to match the menu bar. Keep the red badge separate.
        let existing = button.subviews.first { $0 is UpdateBadge }
        guard updateAvailable else { existing?.removeFromSuperview(); return }
        guard existing == nil else { return }
        let badge = UpdateBadge(frame: .zero)
        badge.setAccessibilityElement(false)
        badge.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(badge)
        let rect = UpdateBadge.rect
        NSLayoutConstraint.activate([
            badge.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: rect.midX - 9),
            badge.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: 9 - rect.midY),
            badge.widthAnchor.constraint(equalToConstant: rect.width),
            badge.heightAnchor.constraint(equalToConstant: rect.height)
        ])
    }

    static func menuBarIcon(updateAvailable: Bool = false) -> NSImage {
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
            if updateAvailable {
                // Leave a narrow gap between the outline and the red badge.
                let context = NSGraphicsContext.current?.cgContext
                context?.saveGState()
                context?.setBlendMode(.clear)
                context?.fillEllipse(in: UpdateBadge.rect.insetBy(dx: -0.75, dy: -0.75))
                context?.restoreGState()
            }
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = updateAvailable ? "\(name) update available" : name
        return icon
    }

    static func opensStatusMenu(for event: NSEvent?) -> Bool {
        guard let event else { return false }
        return event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

private final class UpdateBadge: NSView {
    // Coordinates relative to the unflipped 18 pt smile.
    nonisolated static let rect = NSRect(x: 12, y: 12, width: 6.5, height: 6.5)

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    // Even querying mainApp from a second copy can redirect the login item to that copy.
    private let service: SMAppService? = SweetEmojiApp.isLocalTest ? nil : .mainApp
    private let insertion = Insertion()
    private let log = Logger(subsystem: "com.daviddemri.SweetEmoji", category: "App")
    private lazy var hotKey = HotKey { [weak self] in self?.palette?.toggle() }
    private var palette: Palette?
    private var status: NSStatusItem?
    private let menu = NSMenu()
    private let showItem = NSMenuItem()
    private let preferencesItem = NSMenuItem()
    private var preferences: PreferencesWindow?
    private let updates = Updates()

    func applicationWillFinishLaunching(_ notification: Notification) {
        updates?.prepareNotifications()
    }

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
        hotKey.onChange = { [weak self] in self?.preferences?.refresh() }
        updates?.onChange = { [weak self] in
            guard let self else { return }
            preferences?.availableVersion = updates?.availableVersion
        }
        updates?.start(button: status?.button)
        log.info("Ready. Shortcut registered: \(registered). Insertion: \(self.insertion.canPost).")
        if !registered { hotKey.showRecorder() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { palette?.present() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        updates?.willQuit()
        hotKey.unregister()
        insertion.cancel()
    }

    private func buildMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = SweetEmojiApp.menuBarIcon()
        item.button?.toolTip = SweetEmojiApp.isLocalTest ? "SweetEmoji (Local Test)" : SweetEmojiApp.name
        item.button?.target = self
        item.button?.action = #selector(statusClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        menu.delegate = self
        showItem.action = #selector(showPalette)
        menu.addItem(showItem)
        preferencesItem.title = "Settings…"
        preferencesItem.keyEquivalent = ","
        preferencesItem.action = #selector(showPreferences)
        menu.addItem(preferencesItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(SweetEmojiApp.name)", action: #selector(quit), keyEquivalent: "q")
        for entry in menu.items where !entry.isSeparatorItem { entry.target = self }
        menuNeedsUpdate(menu)
        status = item
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        guard SweetEmojiApp.opensStatusMenu(for: NSApp.currentEvent) else {
            palette?.toggle()
            return
        }
        palette?.dismiss()
        sender.highlight(true)
        defer { sender.highlight(false) }
        let bottom = sender.isFlipped ? sender.bounds.maxY : sender.bounds.minY
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.minX, y: bottom), in: sender)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        showItem.title = "Show \(SweetEmojiApp.name)" + (hotKey.isRegistered ? "      " + hotKey.displayString : "")
        preferencesItem.badge = updates?.availableVersion == nil ? nil : .updates(count: 1)
    }

    @objc private func showPalette() { palette?.present() }
    @objc private func showPreferences() {
        palette?.dismiss()
        if preferences == nil {
            preferences = PreferencesWindow(hotKey: hotKey, loginStatus: { [weak self] in self?.service?.status },
                                            toggleLogin: { [weak self] in self?.toggleLogin() }, updates: updates?.updater)
        }
        preferences?.availableVersion = updates?.availableVersion
        preferences?.show()
    }
    @objc private func quit() { NSApp.terminate(nil) }

    private func configureFirstLaunch() {
        // Never register an Xcode or command-line build as a login item.
        guard let service, Bundle.main.bundleURL.path == "/Applications/\(SweetEmojiApp.name).app" else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "didConfigureLogin") else { return }
        // A fresh installation may have no record at all until its first registration.
        if service.status == .notRegistered || service.status == .notFound { setLogin(true) }
        if service.status == .enabled || service.status == .requiresApproval {
            defaults.set(true, forKey: "didConfigureLogin")
        }
    }

    private func toggleLogin() {
        guard let service else { return }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        } else {
            setLogin(service.status != .enabled)
        }
    }

    private func setLogin(_ enable: Bool) {
        guard let service else { return }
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
