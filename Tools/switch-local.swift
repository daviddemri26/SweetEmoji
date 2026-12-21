// Used by build.sh. Only one SweetEmoji instance can own the global shortcut.
import AppKit

let files = FileManager.default
let installed = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let bundleID = "com.daviddemri.SweetEmoji"
// A synced project directory can acquire Finder metadata that breaks strict signature checks.
let cache = try files.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
let folder = cache.appendingPathComponent(bundleID, isDirectory: true)
let local = folder.appendingPathComponent("SweetEmoji.app", isDirectory: true)
let candidate = CommandLine.arguments.dropFirst(2).first.map { URL(fileURLWithPath: $0, isDirectory: true) }
let target = candidate == nil ? installed : local

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func waitUntil(_ condition: () -> Bool) -> Bool {
    let deadline = Date(timeIntervalSinceNow: 5)
    while !condition() {
        if Date() >= deadline { return false }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    return true
}

func isPreview(_ url: URL) -> Bool {
    guard let bundle = Bundle(url: url), bundle.bundleIdentifier == bundleID else { return false }
    return bundle.object(forInfoDictionaryKey: "SweetEmojiLocalTest") as? Bool == true
}

guard Bundle(url: installed)?.bundleIdentifier == bundleID,
      candidate.map(isPreview) ?? true else {
    fail("Invalid SweetEmoji installation or test build.")
}
let hasLocal = files.fileExists(atPath: local.path)
guard local.resolvingSymlinksInPath().path == local.path,
      !hasLocal || isPreview(local) else {
    fail("Unexpected file in the SweetEmoji build cache.")
}
if candidate != nil {
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
}
let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
guard running.allSatisfy({ $0.bundleURL?.path == installed.path || $0.bundleURL?.path == local.path }) else {
    fail("Quit the other copy of SweetEmoji before switching builds.")
}
for app in running { app.terminate() }
guard waitUntil({ running.allSatisfy(\.isTerminated) }) else {
    fail("SweetEmoji did not quit. No files were replaced.")
}

if let candidate {
    do {
        if hasLocal {
            _ = try files.replaceItemAt(local, withItemAt: candidate, options: .usingNewMetadataOnly)
        } else {
            try files.moveItem(at: candidate, to: local)
        }
    } catch {
        fail("Could not update the preview. Run ./Tools/build.sh --restore. \(error.localizedDescription)")
    }
}

let config = NSWorkspace.OpenConfiguration()
config.activates = false
NSWorkspace.shared.openApplication(at: target, configuration: config) { app, error in
    if let error {
        let recovery = candidate == nil ? "" : " Run ./Tools/build.sh --restore."
        fail(error.localizedDescription + recovery)
    }
    guard app?.bundleURL?.path == target.path else { fail("Unexpected SweetEmoji location.") }
    if candidate == nil && hasLocal {
        do {
            try files.removeItem(at: local)
            _ = rmdir(folder.path) // Only remove an empty cache directory.
        } catch { fail("Could not remove the test build: \(error.localizedDescription)") }
    }
    print("Running \(target.path)")
    exit(0)
}
RunLoop.current.run()
