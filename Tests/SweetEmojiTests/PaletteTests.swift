import AppKit
import Testing
@testable import SweetEmoji

@MainActor
struct PaletteTests {
    @Test func menuBarIconIsAnOutline() throws {
        let icon = SweetEmojiApp.menuBarIcon()
        #expect(icon.isTemplate)
        #expect(icon.accessibilityDescription == SweetEmojiApp.name)
        let data = try #require(icon.tiffRepresentation)
        let image = try #require(NSBitmapImageRep(data: data))
        let size = image.pixelsWide
        #expect(image.hasAlpha)
        #expect(image.colorAt(x: 0, y: 0)?.alphaComponent == 0)
        #expect(image.colorAt(x: size / 2, y: size / 2)?.alphaComponent == 0)
        #expect((image.colorAt(x: size / 2, y: size / 12)?.alphaComponent ?? 0) > 0.5)
    }

    @Test func applicationIdentityMatchesBundle() throws {
        let url = URL(fileURLWithPath: "Resources/Info.plist")
        let plist = try PropertyListDecoder().decode(BundleIdentity.self, from: Data(contentsOf: url))
        #expect(SweetEmojiApp.name == "SweetEmoji")
        #expect(plist.CFBundleName == SweetEmojiApp.name)
        #expect(plist.CFBundleDisplayName == SweetEmojiApp.name)
        #expect(plist.CFBundleExecutable == SweetEmojiApp.name)
        #expect(plist.CFBundleIconFile == SweetEmojiApp.name + ".icns")
        #expect(plist.CFBundleIdentifier == "com.daviddemri.SweetEmoji")
        #expect(plist.LSUIElement)
    }

    private struct BundleIdentity: Decodable {
        let CFBundleName, CFBundleDisplayName, CFBundleExecutable, CFBundleIconFile, CFBundleIdentifier: String
        let LSUIElement: Bool
    }

    @Test func nativeLayoutSearchAndNavigation() throws {
        _ = NSApplication.shared
        let catalog = try Catalog.load()
        let suite = "SweetEmojiTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var recents = Recents(defaults: defaults)
        let choices = "😂❤️👍🙏🔥🥰🎉👀✅🚀😎👏💯🤝🤣💪😍🎂⭐😅".map(String.init)
        for emoji in choices.reversed() { recents.use(emoji) }
        let panel = Palette(catalog: catalog, insertion: Insertion(), recents: recents)
        #expect(panel.title == SweetEmojiApp.name)
        defer { panel.close() }
        let host = try #require(panel.contentView)
        let glass = try #require(host.subviews.compactMap { $0 as? NSGlassEffectView }.first)
        let root = try #require(glass.contentView)
        let scroll = try #require(root.subviews.compactMap { $0 as? NSScrollView }.first)
        let collection = try #require(scroll.documentView as? NSCollectionView)
        let search = try #require(root.subviews.compactMap { $0 as? NSSearchField }.first)
        let buttons = root.subviews.compactMap { $0 as? PaletteButton }
        panel.prepareForDisplay(canPost: true)
        glass.layoutSubtreeIfNeeded()
        collection.layoutSubtreeIfNeeded()
        #expect(glass.frame.size == NSSize(width: 520, height: 528))
        let header = try #require(root.subviews.compactMap { $0 as? NSStackView }.first)
        let icon = try #require(header.arrangedSubviews.first as? NSImageView)
        let name = try #require(header.arrangedSubviews.last as? NSTextField)
        #expect(icon.image != nil)
        #expect(icon.frame.size == NSSize(width: 40, height: 40))
        #expect(name.stringValue == SweetEmojiApp.name)
        #expect(name.font?.pointSize == 20)
        #expect(abs(icon.frame.midY - name.frame.midY) <= 0.5)
        #expect(abs(header.frame.midX - root.bounds.midX) <= 0.5)
        #expect(root.bounds.maxY - header.frame.maxY == 12)
        #expect(header.frame.minY - search.frame.maxY == 12)
        #expect(panel.initialFirstResponder === search)
        #expect(!panel.hasShadow && !panel.isOpaque)
        let path = try #require(host.layer?.shadowPath)
        #expect(path.boundingBoxOfPath == glass.frame)
        for x in [glass.frame.minX + 1, glass.frame.maxX - 1] {
            for y in [glass.frame.minY + 1, glass.frame.maxY - 1] {
                #expect(!path.contains(CGPoint(x: x, y: y)))
            }
        }
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(buttons.count == 10)
        #expect(buttons.allSatisfy { $0.image != nil })
        #expect(collection.numberOfSections == 10)
        #expect(collection.numberOfItems(inSection: 0) == 20)
        let first = try #require(collection.layoutAttributesForItem(at: .init(item: 0, section: 0)))
        let last = try #require(collection.layoutAttributesForItem(at: .init(item: 9, section: 0)))
        let below = try #require(collection.layoutAttributesForItem(at: .init(item: 10, section: 0)))
        #expect(first.frame.minY == last.frame.minY)
        #expect(first.frame.minX == below.frame.minX)
        #expect(below.frame.minY > first.frame.minY)
        #expect(collection.frame.height > scroll.frame.height)
        #expect(buttons.first?.chosen == true)

        func render(_ suffix: String) throws {
            guard let file = ProcessInfo.processInfo.environment["SWEETEMOJI_RENDER_TEST"] else { return }
            // SwiftPM's test runner has no .icns bundle. Capture the built app artwork when available.
            if let sticker = NSImage(contentsOfFile: ".build/SweetEmoji.iconset/icon_128x128.png") {
                icon.image = sticker
            }
            panel.appearance = NSAppearance(named: .darkAqua)
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: file + suffix + ".png"))
        }

        try render("")
        panel.prepareForDisplay(canPost: false)
        glass.layoutSubtreeIfNeeded()
        let enable = try #require(root.subviews.compactMap { $0 as? NSButton }.first { $0.title == "Enable Insertion…" })
        #expect(enable.isHidden == false)
        #expect(scroll.frame.maxY <= enable.frame.minY)
        try render("-copy")

        func searchFor(_ text: String) {
            search.stringValue = text
            panel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
            collection.layoutSubtreeIfNeeded()
        }
        searchFor("coeur")
        #expect(collection.numberOfSections == 1)
        let cell = try #require(collection.item(at: .init(item: 0, section: 0)) as? GlyphItem)
        #expect(cell.button.title == "❤️")
        searchFor("nothingmatchesanything")
        #expect(collection.numberOfSections == 0)
        let flags = try #require(buttons.last)
        flags.performClick(nil)
        #expect(search.stringValue.isEmpty)
        #expect(flags.chosen)
        #expect(scroll.contentView.bounds.minY > 0)
        buttons.first?.performClick(nil)
        #expect(scroll.contentView.bounds.minY == 0)
    }
}
