import AppKit
import Carbon.HIToolbox

@MainActor
final class Palette: NSPanel, NSSearchFieldDelegate {
    private let catalog: Catalog
    private var recents: Recents
    private let insertion: Insertion
    private static let margin: CGFloat = 32
    private static let radius: CGFloat = 20
    private static let logoSize: CGFloat = 40
    private static let headerInset: CGFloat = 12
    private static let searchFrame = NSRect(x: 18, y: 428, width: 484, height: 36)
    private let glass = NSGlassEffectView(frame: NSRect(
        x: margin, y: margin, width: 520, height: searchFrame.maxY + logoSize + 2 * headerInset
    ))
    private let grid = Grid()
    private let search = NSSearchField(frame: searchFrame)
    private let empty = NSTextField(labelWithString: "No results")
    private let copyHint = NSTextField(labelWithString: "Click or press Return to copy")
    private let enable = NSButton(title: "Enable Insertion…", target: nil, action: nil)
    private var categories: [PaletteButton] = []
    private var activeCategory: Int?
    private var showing = false
    private var copyMode = false
    private var outsideClick: Any?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(catalog: Catalog, insertion: Insertion, recents: Recents = Recents()) {
        self.catalog = catalog
        self.insertion = insertion
        self.recents = recents
        let rect = glass.frame.insetBy(dx: -Self.margin, dy: -Self.margin)
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = SweetEmojiApp.name
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // A borderless window shadow can leave a square outline around Liquid Glass.
        // Keep the shadow inside a transparent margin and give it the glass silhouette.
        hasShadow = false
        animationBehavior = .utilityWindow
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let host = NSView(frame: rect)
        host.wantsLayer = true
        host.layer?.shadowColor = NSColor.black.cgColor
        host.layer?.shadowOpacity = 0.23
        host.layer?.shadowRadius = 10
        host.layer?.shadowOffset = CGSize(width: 0, height: -4)
        host.layer?.shadowPath = CGPath(roundedRect: glass.frame, cornerWidth: Self.radius,
                                        cornerHeight: Self.radius, transform: nil)
        glass.cornerRadius = Self.radius
        glass.style = .regular
        let root = NSView(frame: glass.bounds)
        glass.contentView = root
        host.addSubview(glass)
        contentView = host

        addHeader(to: root)
        search.controlSize = .large
        search.font = .systemFont(ofSize: 16)
        search.placeholderString = "Search emoji"
        search.focusRingType = .none
        search.sendsSearchStringImmediately = true
        search.delegate = self
        search.setAccessibilityLabel("Search emoji")
        root.addSubview(search)
        initialFirstResponder = search

        copyHint.frame = NSRect(x: 20, y: 396, width: 290, height: 20)
        copyHint.textColor = .secondaryLabelColor
        copyHint.font = .systemFont(ofSize: 12)
        enable.frame = NSRect(x: 360, y: 396, width: 144, height: 24)
        enable.target = self
        enable.action = #selector(enableInsertion)
        enable.controlSize = .small
        copyHint.isHidden = true
        enable.isHidden = true
        root.addSubview(copyHint)
        root.addSubview(enable)
        root.addSubview(grid.scroll)
        empty.frame = NSRect(x: 0, y: 233, width: root.bounds.width, height: 22)
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.isHidden = true
        root.addSubview(empty)
        grid.onClick = { [weak self] entry in self?.choose(entry) }
        grid.onCategory = { [weak self] category in self?.highlight(category) }
        addCategories(to: root)
        refresh()
    }

    private func addHeader(to root: NSView) {
        // Unbundled SwiftPM runs have no app icon. Use our menu bar smile there.
        let image = Bundle.main.image(forResource: SweetEmojiApp.name + ".icns") ?? SweetEmojiApp.menuBarIcon()
        let icon = NSImageView(image: image)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        let name = NSTextField(labelWithString: SweetEmojiApp.name)
        name.font = .systemFont(ofSize: 20, weight: .semibold)
        name.textColor = .labelColor

        let header = NSStackView(views: [icon, name])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 6
        header.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(header)
        NSLayoutConstraint.activate([
            header.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: Self.headerInset),
            icon.widthAnchor.constraint(equalToConstant: Self.logoSize),
            icon.heightAnchor.constraint(equalToConstant: Self.logoSize)
        ])
    }

    private func addCategories(to root: NSView) {
        let separator = NSBox(frame: NSRect(x: 20, y: 54, width: 480, height: 1))
        separator.boxType = .separator
        separator.alphaValue = 0.45
        root.addSubview(separator)

        let symbols = ["clock", "face.smiling", "hand.raised", "pawprint", "fork.knife",
                       "car", "soccerball", "lightbulb", "heart", "flag"]
        for (index, symbol) in symbols.enumerated() {
            let button = PaletteButton(frame: NSRect(x: 22 + index * 48, y: 7, width: 44, height: 40))
            button.tag = index
            button.isCategory = true
            button.imagePosition = .imageOnly
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: Group.titles[index])
            button.symbolConfiguration = .init(pointSize: 17, weight: .regular)
            button.contentTintColor = .secondaryLabelColor
            button.toolTip = Group.titles[index]
            button.setAccessibilityLabel(Group.titles[index])
            button.action = #selector(categoryPressed(_:))
            button.target = self
            root.addSubview(button)
            categories.append(button)
        }
    }

    private func highlight(_ id: Int?) {
        guard activeCategory != id else { return }
        activeCategory = id
        for button in categories {
            button.chosen = button.tag == id
        }
    }

    @objc private func categoryPressed(_ sender: NSButton) {
        if !search.stringValue.isEmpty {
            search.stringValue = ""
            refresh()
        }
        grid.jump(to: sender.tag)
        makeFirstResponder(search)
    }

    func toggle() {
        if showing { dismiss() } else { present() }
    }

    func present() {
        guard !showing else { return }
        let hasTarget = insertion.captureTarget()
        showing = true
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            setFrameOrigin(NSPoint(x: floor(area.midX - frame.width / 2), y: floor(area.midY - frame.height / 2)))
        }
        prepareForDisplay(canPost: insertion.canPost, hasTarget: hasTarget)
        // Animate the glass and shadow together without delaying keyboard focus or insertion.
        animationBehavior = .none
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.18
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            contentView?.layer?.add(fade, forKey: "appear")
        }
        makeKeyAndOrderFront(nil)
        animationBehavior = .utilityWindow
        makeFirstResponder(search)
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] _ in self?.dismiss()
        }
    }

    func prepareForDisplay(canPost: Bool, hasTarget: Bool = true) {
        search.stringValue = ""
        for button in categories { button.resetHover() }
        copyMode = !canPost || !hasTarget
        copyHint.isHidden = !copyMode
        enable.isHidden = canPost
        grid.setCopyHintVisible(copyMode)
        refresh()
    }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }

    func dismiss() {
        guard showing else { return }
        hide()
        insertion.cancel()
    }

    private func hide() {
        showing = false
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
        orderOut(nil)
    }

    @objc private func enableInsertion() {
        dismiss()
        insertion.requestAccess()
    }

    private func choose(_ entry: Entry, copy: Bool = false) {
        guard showing else { return }
        let shouldCopy = copy || copyMode
        hide()
        if shouldCopy {
            insertion.copy(entry.emoji)
            recents.use(entry.emoji)
        } else {
            insertion.insert(entry.emoji) { [weak self] sent in
                if sent { self?.recents.use(entry.emoji) }
                else if self?.showing == false { NSSound.beep() }
            }
        }
    }

    func controlTextDidChange(_ obj: Notification) { refresh() }

    private func refresh() {
        let groups = catalog.sections(query: search.stringValue, recents: recents.values)
        categories.first?.isEnabled = !recents.values.isEmpty
        grid.display(groups)
        empty.isHidden = !groups.isEmpty
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command {
            let editor = search.currentEditor()
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": editor?.selectAll(nil)
            case "x": editor?.cut(nil)
            case "v": editor?.paste(nil)
            case "c":
                if (editor?.selectedRange.length ?? 0) > 0 { editor?.copy(nil) }
                else if let entry = grid.selected { choose(entry, copy: true) }
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type),
           let shape = contentView?.layer?.shadowPath,
           !shape.contains(event.locationInWindow) {
            dismiss()
            return
        }
        guard event.type == .keyDown, (search.currentEditor() as? NSTextView)?.hasMarkedText() != true,
              event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else {
            super.sendEvent(event)
            return
        }
        switch Int(event.keyCode) {
        case kVK_Escape: dismiss()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if let entry = grid.selected { choose(entry) }
        case kVK_LeftArrow: grid.move(.left)
        case kVK_RightArrow: grid.move(.right)
        case kVK_UpArrow: grid.move(.up)
        case kVK_DownArrow: grid.move(.down)
        default: super.sendEvent(event)
        }
    }
}
