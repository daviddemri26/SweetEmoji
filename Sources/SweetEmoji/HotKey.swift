import AppKit
import Carbon.HIToolbox

private struct Shortcut: Codable {
    let code: UInt32
    let modifiers: UInt32
    let label: String

    static let standard = Shortcut(code: UInt32(kVK_ANSI_E), modifiers: UInt32(controlKey), label: "⌃E")

    // Carbon modifier masks start at bit 8, above the virtual key code.
    var identifier: EventHotKeyID { EventHotKeyID(signature: 0x5377456D, id: modifiers | code) }

    @MainActor static func from(_ event: NSEvent) -> Shortcut? {
        let flags = event.modifierFlags
        guard !flags.intersection([.control, .option, .command]).isEmpty,
              !flags.contains(.function),
              let key = event.characters(byApplyingModifiers: []), key.count == 1,
              key.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }

        var modifiers: UInt32 = 0
        var label = ""
        if flags.contains(.control) { modifiers |= UInt32(controlKey); label += "⌃" }
        if flags.contains(.option)  { modifiers |= UInt32(optionKey); label += "⌥" }
        if flags.contains(.shift)   { modifiers |= UInt32(shiftKey); label += "⇧" }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey); label += "⌘" }
        label += key == " " ? "Space" : key.uppercased()
        return Shortcut(code: UInt32(event.keyCode), modifiers: modifiers, label: label)
    }
}

@MainActor
final class HotKey {
    private static let defaultsKey = "globalShortcut"
    private var shortcut: Shortcut
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var recorder: ShortcutRecorder?
    private let onPress: @MainActor () -> Void

    var displayString: String { shortcut.label }
    var isRegistered: Bool { registration != nil }
    var onChange: (() -> Void)?

    init(onPress: @escaping @MainActor () -> Void) {
        self.onPress = onPress
        shortcut = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }

    isolated deinit { unregister() }

    @discardableResult
    func register() -> Bool { activate(shortcut) }

    func unregister() {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        registration = nil
        handler = nil
    }

    func showRecorder() {
        if recorder == nil {
            recorder = ShortcutRecorder { [weak self] candidate in
                guard let self, let data = try? JSONEncoder().encode(candidate),
                      self.activate(candidate) else { return false }
                if !SweetEmojiApp.isLocalTest { UserDefaults.standard.set(data, forKey: Self.defaultsKey) }
                self.onChange?()
                return true
            }
        }
        recorder?.show(current: shortcut, available: isRegistered)
    }

    private func activate(_ candidate: Shortcut) -> Bool {
        if isRegistered && candidate.identifier.id == shortcut.identifier.id { return true }
        if handler == nil && !installHandler() { return false }

        // Only release the current shortcut once macOS accepts the replacement.
        var newRegistration: EventHotKeyRef?
        let status = RegisterEventHotKey(
            candidate.code, candidate.modifiers, candidate.identifier,
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &newRegistration
        )
        guard status == noErr, let newRegistration else { return false }
        if let registration { UnregisterEventHotKey(registration) }
        shortcut = candidate
        registration = newRegistration
        return true
    }

    private func installHandler() -> Bool {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            guard let event, let context,
                  GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr
            else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            // Carbon delivers application events on the main thread.
            return MainActor.assumeIsolated {
                let expected = owner.shortcut.identifier
                guard owner.isRegistered, id.signature == expected.signature, id.id == expected.id
                else { return OSStatus(eventNotHandledErr) }
                if let recorder = owner.recorder, recorder.isVisible {
                    recorder.select(owner.shortcut)
                } else {
                    owner.onPress()
                }
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }
}

@MainActor
private final class ShortcutRecorder: NSPanel {
    private let applyShortcut: (Shortcut) -> Bool
    private let preview = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "")
    private let save = NSButton(title: "Save", target: nil, action: nil)
    private var pending: Shortcut?

    override var canBecomeKey: Bool { true }

    init(applyShortcut: @escaping (Shortcut) -> Bool) {
        self.applyShortcut = applyShortcut
        super.init(contentRect: NSRect(x: 0, y: 0, width: 344, height: 148),
                   styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Change Shortcut"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        preview.font = .systemFont(ofSize: 26, weight: .medium)
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelOperation(_:)))
        cancel.keyEquivalent = "\u{1b}"
        save.target = self
        save.action = #selector(confirm)
        save.keyEquivalent = "\r"

        let buttons = NSStackView(views: [cancel, save])
        let stack = NSStackView(views: [preview, hint, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(20, after: hint)
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let contentView else { return }
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            save.widthAnchor.constraint(greaterThanOrEqualToConstant: 80)
        ])
    }

    func show(current: Shortcut, available: Bool) {
        select(current)
        if !available { showConflict() }
        center()
        makeKeyAndOrderFront(nil)
    }

    func select(_ shortcut: Shortcut) {
        pending = shortcut
        preview.stringValue = shortcut.label
        hint.stringValue = "Press a shortcut with ⌃, ⌥ or ⌘."
        hint.textColor = .secondaryLabelColor
        save.isEnabled = true
    }

    private func showConflict() {
        hint.stringValue = "Shortcut unavailable. Try another."
        hint.textColor = .systemRed
        save.isEnabled = false
    }

    @objc private func confirm() {
        guard save.isEnabled, let pending else { return }
        if applyShortcut(pending) { orderOut(nil) } else { showConflict() }
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    // Handle only events sent to this window. Command equivalents arrive before keyDown.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, isKeyWindow else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && isKeyWindow { record(event) }
        else { super.sendEvent(event) }
    }

    private func record(_ event: NSEvent) {
        guard !event.isARepeat else { return }
        switch Int(event.keyCode) {
        case kVK_Escape: cancelOperation(nil)
        case kVK_Return, kVK_ANSI_KeypadEnter: confirm()
        default:
            if let candidate = Shortcut.from(event) {
                select(candidate)
            } else {
                hint.stringValue = "Use ⌃, ⌥ or ⌘ with a letter, number or symbol."
                hint.textColor = .systemRed
                save.isEnabled = false
            }
        }
    }
}
