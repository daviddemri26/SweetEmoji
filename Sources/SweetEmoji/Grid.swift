import AppKit

struct GridPosition: Equatable {
    static let columns = 10
    let section: Int
    let item: Int
    var path: IndexPath { IndexPath(item: item, section: section) }
    enum Direction { case left, right, up, down }

    func moved(_ direction: Direction, in groups: [Group]) -> Self {
        let width = Self.columns
        let end = groups[section].entries.count - 1
        let column = item % width
        switch direction {
        case .left where item > 0: return Self(section: section, item: item - 1)
        case .right where item < end: return Self(section: section, item: item + 1)
        case .up where item >= width: return Self(section: section, item: item - width)
        case .down where item / width < end / width:
            return Self(section: section, item: min(end, item + width))
        case .up, .left:
            guard section > 0 else { return self }
            let last = groups[section - 1].entries.count - 1
            let offset = direction == .left ? last : min(last, last / width * width + column)
            return Self(section: section - 1, item: offset)
        case .down, .right:
            guard section + 1 < groups.count else { return self }
            let last = groups[section + 1].entries.count - 1
            return Self(section: section + 1, item: direction == .right ? 0 : min(last, column))
        }
    }
}

@MainActor
final class PaletteButton: NSButton {
    var chosen = false {
        didSet {
            guard chosen != oldValue else { return }
            if isCategory {
                fadeHighlight(duration: 0.30)
                contentTintColor = chosen ? .controlAccentColor : .secondaryLabelColor
            }
            needsDisplay = true
        }
    }
    private var hovered = false
    var isCategory = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        title = ""
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resetHover()
    }

    func resetHover() {
        layer?.removeAnimation(forKey: kCATransition)
        if hovered {
            hovered = false
            needsDisplay = true
        }
    }

    override func mouseEntered(with event: NSEvent) { setHovered(isEnabled) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }

    private func setHovered(_ value: Bool) {
        guard hovered != value else { return }
        hovered = value
        fadeHighlight(duration: 0.24, timing: value ? .easeOut : .easeInEaseOut)
        needsDisplay = true
    }

    private func fadeHighlight(duration: TimeInterval, timing: CAMediaTimingFunctionName = .easeInEaseOut) {
        guard window?.isVisible == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: timing)
        layer?.add(fade, forKey: kCATransition)
    }

    override func draw(_ dirtyRect: NSRect) {
        if chosen || hovered || isHighlighted {
            let color = chosen ? NSColor.controlAccentColor : NSColor.labelColor
            let opacity: CGFloat = chosen ? (hovered ? 0.30 : 0.24) : 0.10
            color.withAlphaComponent(opacity).setFill()
            let side = min(bounds.width, bounds.height) - 2
            let box = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
            let radius = isCategory ? side / 2 : 10
            NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill()
        }
        super.draw(dirtyRect)
    }
}

final class GlyphItem: NSCollectionViewItem {
    static let reuse = NSUserInterfaceItemIdentifier("emoji")
    let button = PaletteButton(frame: NSRect(x: 0, y: 0, width: 48, height: 42))
    private static let emojiFont = NSFont(name: "AppleColorEmoji", size: 30) ?? .systemFont(ofSize: 30)

    override func loadView() {
        button.font = Self.emojiFont
        button.alignment = .center
        view = button
    }

    func configure(_ entry: Entry, selected: Bool) {
        button.resetHover()
        button.title = entry.emoji
        button.setAccessibilityLabel(entry.name)
        button.toolTip = entry.name
        button.chosen = selected
    }
}

final class SectionHeader: NSView, NSCollectionViewElement {
    static let reuse = NSUserInterfaceItemIdentifier("section")
    let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.font = .systemFont(ofSize: 13.5, weight: .regular)
        label.textColor = .labelColor.withAlphaComponent(0.72)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    override func layout() {
        super.layout()
        label.frame = NSRect(x: 8, y: 4, width: max(0, bounds.width - 16), height: 20)
    }
}

@MainActor
final class Grid: NSObject, NSCollectionViewDataSource {
    let scroll = NSScrollView(frame: NSRect(x: 12, y: 58, width: 496, height: 358))
    let collection = NSCollectionView()
    private let flow = NSCollectionViewFlowLayout()
    private(set) var groups: [Group] = []
    private var cursor: GridPosition? {
        didSet {
            highlight(oldValue, false)
            highlight(cursor, true)
        }
    }
    var onClick: ((Entry) -> Void)?
    var onCategory: ((Int?) -> Void)?

    var selected: Entry? {
        guard let cursor else { return nil }
        return groups[cursor.section].entries[cursor.item]
    }

    override init() {
        super.init()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        collection.backgroundColors = [.clear]
        collection.isSelectable = false
        collection.frame = scroll.contentView.bounds
        collection.autoresizingMask = [.width]
        flow.minimumInteritemSpacing = 0
        flow.minimumLineSpacing = 0
        flow.headerReferenceSize = NSSize(width: 1, height: 29)
        collection.collectionViewLayout = flow
        collection.register(GlyphItem.self, forItemWithIdentifier: GlyphItem.reuse)
        collection.register(SectionHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                            withIdentifier: SectionHeader.reuse)
        collection.dataSource = self
        scroll.documentView = collection
        updateWidth()
        let clip = scroll.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(didScroll),
            name: NSView.boundsDidChangeNotification, object: clip)
        NotificationCenter.default.addObserver(self, selector: #selector(updateWidth),
            name: NSView.frameDidChangeNotification, object: clip)
    }

    func setCopyHintVisible(_ visible: Bool) {
        scroll.frame.size.height = visible ? 330 : 358
        updateWidth()
    }

    @objc private func updateWidth() {
        let width = scroll.contentSize.width
        let side = floor((width - 16) / CGFloat(GridPosition.columns))
        let height: CGFloat = scroll.frame.height < 358 ? 38 : 42
        guard side > 0, flow.itemSize.width != side || flow.itemSize.height != height else { return }
        let inset = (width - CGFloat(GridPosition.columns) * side) / 2
        flow.itemSize = NSSize(width: side, height: height)
        flow.sectionInset = NSEdgeInsets(top: 0, left: inset, bottom: 4, right: inset)
    }

    func display(_ groups: [Group]) {
        cursor = nil
        self.groups = groups
        collection.reloadData()
        collection.layoutSubtreeIfNeeded()
        collection.scroll(.zero)
        cursor = groups.isEmpty ? nil : GridPosition(section: 0, item: 0)
        onCategory?(groups.first?.category)
    }

    private func highlight(_ position: GridPosition?, _ value: Bool) {
        guard let position, let cell = collection.item(at: position.path) as? GlyphItem else { return }
        cell.button.chosen = value
    }

    func move(_ direction: GridPosition.Direction) {
        guard let cursor else { return }
        let next = cursor.moved(direction, in: groups)
        self.cursor = next
        guard let frame = collection.layoutAttributesForItem(at: next.path)?.frame else { return }
        var visible = frame
        if next.item < GridPosition.columns {
            visible.origin.y -= flow.headerReferenceSize.height
            visible.size.height += flow.headerReferenceSize.height
        }
        collection.scrollToVisible(visible)
    }

    func jump(to category: Int) {
        guard let section = groups.firstIndex(where: { $0.category == category }) else { return }
        let start = GridPosition(section: section, item: 0)
        cursor = start
        guard let frame = collection.layoutAttributesForItem(at: start.path)?.frame else { return }
        collection.scroll(NSPoint(x: 0, y: max(0, frame.minY - flow.headerReferenceSize.height)))
        onCategory?(category)
    }

    @objc private func didScroll() {
        // Probe the first column just below the heading to avoid enumerating the grid on every pixel.
        let point = NSPoint(x: flow.sectionInset.left + flow.itemSize.width / 2,
                            y: collection.visibleRect.minY + flow.headerReferenceSize.height + 1)
        guard let index = collection.indexPathForItem(at: point), groups.indices.contains(index.section) else { return }
        onCategory?(groups[index.section].category)
        // Keep Return and the next arrow press on screen after a long trackpad scroll.
        if let cursor, let frame = collection.layoutAttributesForItem(at: cursor.path)?.frame,
           !frame.intersects(collection.visibleRect) {
            self.cursor = GridPosition(section: index.section, item: index.item)
        }
    }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { groups.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        groups[section].entries.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath)
        -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: GlyphItem.reuse, for: indexPath) as! GlyphItem
        item.configure(groups[indexPath.section].entries[indexPath.item], selected: cursor?.path == indexPath)
        item.button.target = self
        item.button.action = #selector(picked(_:))
        return item
    }

    @objc private func picked(_ sender: NSButton) {
        guard let path = collection.indexPathForItem(at: sender.convert(
                NSPoint(x: sender.bounds.midX, y: sender.bounds.midY), to: collection)) else { return }
        onClick?(groups[path.section].entries[path.item])
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> NSView {
        let header = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: SectionHeader.reuse,
                                                           for: indexPath) as! SectionHeader
        header.label.stringValue = groups[indexPath.section].title
        return header
    }
}
