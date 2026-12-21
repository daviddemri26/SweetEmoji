import AppKit
import Testing
@testable import SweetEmoji

@MainActor
struct StatusItemTests {
    @Test func onlySecondaryClicksOpenMenu() throws {
        _ = NSApplication.shared
        func click(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: flags,
                                            timestamp: 0, windowNumber: 0, context: nil,
                                            eventNumber: 0, clickCount: 1, pressure: 0))
        }

        let left = try click(.leftMouseUp)
        let right = try click(.rightMouseUp)
        let controlClick = try click(.leftMouseUp, .control)
        #expect(!SweetEmojiApp.opensStatusMenu(for: nil))
        #expect(!SweetEmojiApp.opensStatusMenu(for: left))
        #expect(SweetEmojiApp.opensStatusMenu(for: right))
        #expect(SweetEmojiApp.opensStatusMenu(for: controlClick))
    }
}
