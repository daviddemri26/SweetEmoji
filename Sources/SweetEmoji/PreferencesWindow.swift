import AppKit
import ServiceManagement

@MainActor
protocol ShortcutPreferences: AnyObject {
    var displayString: String { get }
    var isRegistered: Bool { get }
    func showRecorder()
}

extension HotKey: ShortcutPreferences {}

@MainActor
final class PreferencesWindow: NSWindow {
    private let hotKey: any ShortcutPreferences
    private let installedVersion: String?
    private let loginStatus: () -> SMAppService.Status?
    private let toggleLogin: () -> Void
    private let updates: (any UpdatePreferences)?
    private let version = NSTextField(labelWithString: "")
    private let shortcut = NSTextField(labelWithString: "")
    private let login = NSSwitch()
    private let approval = NSButton(title: "Open Settings…", target: nil, action: nil)
    private let checks = NSSwitch()
    private let install = NSSwitch()
    private let checkNow = NSButton(title: "Check for Updates…", target: nil, action: nil)
    var availableVersion: String? { didSet { refresh() } }

    init(hotKey: any ShortcutPreferences, loginStatus: @escaping () -> SMAppService.Status?,
         toggleLogin: @escaping () -> Void, updates: (any UpdatePreferences)?,
         installedVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) {
        self.hotKey = hotKey
        self.installedVersion = installedVersion
        self.loginStatus = loginStatus
        self.toggleLogin = toggleLogin
        self.updates = updates
        super.init(contentRect: NSRect(x: 0, y: 0, width: 408, height: 270),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "Settings"
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        titlebarAppearsTransparent = true
        buildContent()
        refresh()
        center()
    }

    func show() {
        refresh()
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    override func becomeKey() {
        super.becomeKey()
        refresh()
    }

    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .control, .shift, .option]) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func buildContent() {
        guard let contentView else { return }
        let image = Bundle.main.image(forResource: SweetEmojiApp.name + ".icns") ?? SweetEmojiApp.menuBarIcon()
        let icon = NSImageView(image: image)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        let name = NSTextField(labelWithString: SweetEmojiApp.name)
        name.font = .systemFont(ofSize: 17, weight: .semibold)
        version.font = .systemFont(ofSize: 12)
        let identity = NSStackView(views: [name, version])
        identity.orientation = .vertical
        identity.alignment = .leading
        identity.spacing = 2
        checkNow.target = self
        checkNow.action = #selector(checkForUpdates)
        let header = NSStackView(views: [icon, identity, NSView(), checkNow])
        header.spacing = 8
        header.alignment = .centerY

        let change = NSButton(title: "Change…", target: self, action: #selector(changeShortcut))
        change.setAccessibilityLabel("Change keyboard shortcut")
        shortcut.font = .systemFont(ofSize: 14, weight: .medium)
        shortcut.textColor = .secondaryLabelColor
        login.target = self
        login.action = #selector(changeLogin)
        approval.target = self
        approval.action = login.action
        checks.target = self
        checks.action = #selector(changeChecks)
        install.target = self
        install.action = #selector(changeInstallation)
        let general = group(row("Keyboard shortcut", shortcut, change), row("Launch at login", login, approval))
        let automatic = group(row("Check for updates automatically", checks),
                              row("Install updates automatically", install))
        let stack = NSStackView(views: [header, general, automatic])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 52),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            general.widthAnchor.constraint(equalTo: stack.widthAnchor),
            automatic.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    private func row(_ title: String, _ controls: NSView...) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        for control in controls where control is NSSwitch { control.setAccessibilityLabel(title) }
        let row = NSStackView(views: [label, NSView()] + controls)
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    private func group(_ first: NSStackView, _ second: NSStackView) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 12
        box.borderWidth = 0
        box.fillColor = .quaternarySystemFill
        box.contentViewMargins = .zero
        let separator = NSBox()
        separator.boxType = .separator
        separator.alphaValue = 0.55
        for view in [first, separator, second] {
            box.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14).isActive = true
            view.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14).isActive = true
        }
        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: 84),
            first.topAnchor.constraint(equalTo: box.topAnchor),
            first.bottomAnchor.constraint(equalTo: box.centerYAnchor),
            separator.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            second.topAnchor.constraint(equalTo: box.centerYAnchor),
            second.bottomAnchor.constraint(equalTo: box.bottomAnchor)
        ])
        return box
    }

    func refresh() {
        shortcut.stringValue = hotKey.isRegistered ? hotKey.displayString : "Unavailable"
        let status = loginStatus()
        login.isEnabled = status != nil
        login.state = status == .enabled ? .on : .off
        login.isHidden = status == .requiresApproval
        approval.isHidden = !login.isHidden
        approval.toolTip = "Allow SweetEmoji in System Settings → Login Items"
        version.stringValue = availableVersion.map { "Version \($0) available" }
            ?? installedVersion.map { "Version \($0)" } ?? "Development build"
        version.textColor = availableVersion == nil ? .secondaryLabelColor : .controlAccentColor
        checkNow.title = availableVersion == nil ? "Check for Updates…" : "View Update…"
        checkNow.isEnabled = updates?.canCheckForUpdates == true
        checks.isEnabled = updates != nil
        checks.state = updates?.automaticallyChecksForUpdates == true ? .on : .off
        install.isEnabled = checks.state == .on && updates?.allowsAutomaticUpdates == true
        install.state = install.isEnabled && updates?.automaticallyDownloadsUpdates == true ? .on : .off
        let disabled = "Unavailable in local builds"
        login.toolTip = status == nil ? disabled : nil
        checkNow.toolTip = updates == nil ? disabled : nil
        checks.toolTip = updates == nil ? disabled : "Check once a day while SweetEmoji is running"
        install.toolTip = updates == nil ? disabled : "Download updates and install them when SweetEmoji quits"
    }

    @objc private func changeShortcut() { hotKey.showRecorder() }
    @objc private func changeLogin() { toggleLogin(); refresh() }

    @objc private func changeChecks() {
        guard let updates else { return }
        if checks.state == .off { updates.automaticallyDownloadsUpdates = false }
        updates.automaticallyChecksForUpdates = checks.state == .on
        refresh()
    }

    @objc private func changeInstallation() {
        guard let updates, updates.automaticallyChecksForUpdates, updates.allowsAutomaticUpdates else { return }
        updates.automaticallyDownloadsUpdates = install.state == .on
        refresh()
    }

    @objc private func checkForUpdates() {
        guard let updates, updates.canCheckForUpdates else { return }
        updates.checkForUpdates()
    }
}
