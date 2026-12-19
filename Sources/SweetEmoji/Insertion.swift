import AppKit
import Carbon.HIToolbox

@MainActor
final class Insertion {
    private var target: NSRunningApplication?
    private var pending: Task<Void, Never>?

    var canPost: Bool { CGPreflightPostEventAccess() }

    func requestAccess() {
        if !canPost { _ = CGRequestPostEventAccess() }
    }

    func captureTarget() -> Bool {
        cancel()
        guard !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication,
              app != .current, app.processIdentifier > 0 else { return false }
        target = app
        return true
    }

    func cancel() {
        target = nil
        pending?.cancel()
        pending = nil
    }

    func insert(_ text: String, completion: @escaping @MainActor (Bool) -> Void) {
        guard let app = target else {
            completion(false)
            return
        }
        target = nil // Each opening authorizes at most one keystroke.
        pending = Task {
            let sent = await send(text, to: app)
            if !Task.isCancelled { pending = nil }
            completion(sent)
        }
    }

    func copy(_ text: String) {
        cancel()
        guard !text.isEmpty else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    private func send(_ text: String, to app: NSRunningApplication) async -> Bool {
        guard !text.isEmpty, app == NSWorkspace.shared.frontmostApplication else { return false }

        // Let the panel resign key and wait briefly for shortcut modifiers to lift.
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(10))
            guard !Task.isCancelled, !app.isTerminated,
                  app == NSWorkspace.shared.frontmostApplication,
                  !IsSecureEventInputEnabled() else { return false }
            if NSEvent.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) {
                return post(text, to: app.processIdentifier)
            }
        }
        return false
    }

    private func post(_ text: String, to pid: pid_t) -> Bool {
        guard pid > 0, canPost,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false)
        else { return false }

        let units = Array(text.utf16)
        for event in [down, up] {
            event.flags = []
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        }
        // Quartz does not acknowledge insertion. Retrying could duplicate the emoji.
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
