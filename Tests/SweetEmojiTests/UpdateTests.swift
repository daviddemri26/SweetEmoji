import AppKit
import ServiceManagement
import Testing
@testable import SweetEmoji

@MainActor
struct UpdateTests {
    private final class TestShortcut: ShortcutPreferences {
        var displayString = "⌃E"
        var isRegistered = true
        var recorderOpened = false
        func showRecorder() { recorderOpened = true }
    }

    private final class Preferences: UpdatePreferences {
        var automaticallyChecksForUpdates = true
        var automaticallyDownloadsUpdates = false
        var allowsAutomaticUpdates = true
        var canCheckForUpdates = true
        var manualChecks = 0
        func checkForUpdates() { manualChecks += 1 }
    }

    @Test func previewsAndUnconfiguredBuildsSkipSparkle() throws {
        let key = Data(repeating: 1, count: 32).base64EncodedString()
        #expect(Updates(isLocalTest: true, publicKey: key) == nil)
        #expect(Updates(isLocalTest: false, publicKey: nil) == nil)
        #expect(Updates(isLocalTest: false, publicKey: "invalid") == nil)
        let updates = try #require(Updates(isLocalTest: false, publicKey: key))
        #expect(updates.supportsGentleScheduledUpdateReminders)
    }

    private func views(in root: NSView) -> [NSView] {
        [root] + root.subviews.flatMap { views(in: $0) }
    }

    @Test func preferenceSwitchesAndManualCheck() throws {
        _ = NSApplication.shared
        let preferences = Preferences()
        var status = SMAppService.Status.enabled
        var toggleCount = 0
        let shortcut = TestShortcut()
        let window = PreferencesWindow(hotKey: shortcut, loginStatus: { status },
                                       toggleLogin: { toggleCount += 1 }, updates: preferences,
                                       installedVersion: "1.1.0")
        defer { window.close() }
        let host = try #require(window.contentView)
        host.layoutSubtreeIfNeeded()
        let controls = views(in: host)
        let switches = controls.compactMap { $0 as? NSSwitch }
        let buttons = controls.compactMap { $0 as? NSButton }
        let login = try #require(switches.first { $0.accessibilityLabel() == "Launch at login" })
        let checks = try #require(switches.first { $0.accessibilityLabel() == "Check for updates automatically" })
        let install = try #require(switches.first { $0.accessibilityLabel() == "Install updates automatically" })
        let check = try #require(buttons.first { $0.title == "Check for Updates…" })
        let approval = try #require(buttons.first { $0.title == "Open Settings…" })
        #expect(window.title == "Settings")
        #expect(!window.isReleasedWhenClosed)
        #expect(login.state == .on && approval.isHidden)
        #expect(checks.state == .on)
        #expect(install.state == .off && install.isEnabled)
        let change = try #require(buttons.first { $0.title == "Change…" })
        let shortcutLabel = try #require(controls.compactMap { $0 as? NSTextField }.first { $0.stringValue == "⌃E" })
        for control in switches {
            let rect = control.convert(control.bounds, to: host)
            #expect(host.bounds.contains(rect) && rect.width > 0 && rect.height > 0)
        }

        func render(_ suffix: String, appearance: NSAppearance.Name) throws {
            guard let file = ProcessInfo.processInfo.environment["SWEETEMOJI_RENDER_TEST"] else { return }
            if let icon = controls.compactMap({ $0 as? NSImageView }).first,
               let sticker = NSImage(contentsOfFile: ".build/SweetEmoji.iconset/icon_128x128.png") {
                icon.image = sticker
            }
            window.appearance = NSAppearance(named: appearance)
            host.wantsLayer = true
            host.effectiveAppearance.performAsCurrentDrawingAppearance {
                host.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            }
            host.needsDisplay = true
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: file + suffix + ".png"))
        }
        try render("-preferences", appearance: .aqua)
        window.availableVersion = "1.2.0"
        #expect(check.title == "View Update…")
        try render("-preferences-update", appearance: .darkAqua)
        change.performClick(nil)
        #expect(shortcut.recorderOpened)
        shortcut.displayString = "⌥S"
        window.refresh()
        #expect(shortcutLabel.stringValue == "⌥S")
        check.performClick(nil)
        #expect(preferences.manualChecks == 1)
        window.availableVersion = nil
        #expect(check.title == "Check for Updates…")
        install.performClick(nil)
        #expect(preferences.automaticallyDownloadsUpdates)
        checks.performClick(nil)
        #expect(!preferences.automaticallyChecksForUpdates)
        #expect(!preferences.automaticallyDownloadsUpdates)
        #expect(!install.isEnabled && install.state == .off)
        check.performClick(nil)
        #expect(preferences.manualChecks == 2)
        checks.performClick(nil)
        #expect(install.isEnabled && install.state == .off)
        preferences.canCheckForUpdates = false
        preferences.allowsAutomaticUpdates = false
        status = .requiresApproval
        window.refresh()
        #expect(!check.isEnabled && !install.isEnabled)
        #expect(login.isHidden && !approval.isHidden)
        approval.performClick(nil)
        #expect(toggleCount == 1)
    }

    @Test func localWindowKeepsProductionSettingsDisabled() throws {
        _ = NSApplication.shared
        let window = PreferencesWindow(hotKey: HotKey {}, loginStatus: { nil }, toggleLogin: {}, updates: nil)
        defer { window.close() }
        let controls = views(in: try #require(window.contentView))
        #expect(controls.compactMap { $0 as? NSSwitch }.allSatisfy { !$0.isEnabled })
        let check = try #require(controls.compactMap { $0 as? NSButton }.first { $0.title == "Check for Updates…" })
        #expect(!check.isEnabled)
    }

    @Test func reminderShowsASolidRedBadgeWithoutBlockingClicks() throws {
        _ = NSApplication.shared
        let button = NSButton(image: SweetEmojiApp.menuBarIcon(), target: nil, action: nil)
        button.isBordered = false
        button.frame = NSRect(x: 0, y: 0, width: 28, height: 24)
        button.layoutSubtreeIfNeeded()
        let original = button.subviews
        SweetEmojiApp.setStatusIcon(on: button, updateAvailable: true)
        SweetEmojiApp.setStatusIcon(on: button, updateAvailable: true)
        button.layoutSubtreeIfNeeded()
        #expect(button.image?.isTemplate == true)
        #expect(button.image?.accessibilityDescription == "SweetEmoji update available")
        #expect(button.subviews.count == original.count + 1)
        let badge = try #require(button.subviews.first { !original.contains($0) })
        #expect(badge.frame.midX > button.bounds.midX)
        #expect(button.isFlipped ? badge.frame.midY < button.bounds.midY : badge.frame.midY > button.bounds.midY)
        #expect(badge.hitTest(NSPoint(x: badge.frame.midX, y: badge.frame.midY)) == nil)
        let bitmap = try #require(badge.bitmapImageRepForCachingDisplay(in: badge.bounds))
        badge.cacheDisplay(in: badge.bounds, to: bitmap)
        #expect(bitmap.pixelsWide == bitmap.pixelsHigh)
        for y in [bitmap.pixelsHigh / 4, bitmap.pixelsHigh / 2, 3 * bitmap.pixelsHigh / 4] {
            let color = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: y)?.usingColorSpace(.sRGB))
            #expect(color.alphaComponent > 0.95 && color.redComponent > 0.8)
            #expect(color.greenComponent < 0.4 && color.blueComponent < 0.4)
        }
        #expect(bitmap.colorAt(x: 0, y: 0)?.alphaComponent == 0)
        SweetEmojiApp.setStatusIcon(on: button, updateAvailable: false)
        #expect(button.subviews == original)
        #expect(button.image?.accessibilityDescription == SweetEmojiApp.name)
    }
}
