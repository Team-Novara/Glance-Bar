import AppKit
import CoreGraphics
import Foundation
import Darwin

struct SmokeFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func windows(of pid: pid_t) -> [[String: Any]] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let all = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    return all.filter { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid }
}

func bounds(_ window: [String: Any]) -> CGRect? {
    guard let b = window[kCGWindowBounds as String] as? [String: CGFloat],
          let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"] else { return nil }
    return CGRect(x: x, y: y, width: width, height: height)
}

func hasVisibleWindow(_ app: NSRunningApplication) -> Bool {
    windows(of: app.processIdentifier).compactMap(bounds).contains { $0.width >= 100 && $0.height >= 30 }
}

func log(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func isRunning(_ pid: pid_t) -> Bool {
    kill(pid, 0) == 0 || errno == EPERM
}

@MainActor
func requireWindow(_ app: NSRunningApplication, visible: Bool) async throws {
    // The launch completion identifies the instance. NSRunningApplication's cached
    // flags can lag reality outside an AppKit application event loop.
    var consecutive = 0
    for poll in 0..<90 {
        guard isRunning(app.processIdentifier) else { throw SmokeFailure("The installed process exited during the window check.") }
        let observed = hasVisibleWindow(app)
        if poll % 20 == 0 {
            log("Window poll pid=\(app.processIdentifier) desiredVisible=\(visible) observedVisible=\(observed) ownedOnscreen=\(windows(of: app.processIdentifier).count) appKitFinished=\(app.isFinishedLaunching) appKitTerminated=\(app.isTerminated)")
        }
        consecutive = observed == visible ? consecutive + 1 : 0
        if consecutive >= (visible ? 7 : 17) { return }
        try await Task.sleep(nanoseconds: 500_000_000)
    }
    throw SmokeFailure("Installed window failed to reach stable visible=\(visible).")
}

@MainActor
func openBundle(_ bundle: URL, newInstance: Bool, login: Bool = false) async throws -> NSRunningApplication {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.createsNewApplicationInstance = newInstance
    configuration.activates = !login
    configuration.arguments = login ? ["--minimized"] : []
    let app: NSRunningApplication = try await withCheckedThrowingContinuation { continuation in
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { launched, error in
            if let launched = launched {
                continuation.resume(returning: launched)
            } else {
                continuation.resume(throwing: error ?? CocoaError(.executableLoad))
            }
        }
    }
    guard app.bundleURL?.resolvingSymlinksInPath().path == bundle.path else {
        throw SmokeFailure("Launch Services returned a different installation.")
    }
    log("Launch Services acknowledged installed bundle pid=\(app.processIdentifier) newInstance=\(newInstance) login=\(login)")
    return app
}

// A menu-bar status item is sometimes owned by Control Center. Only post to the
// test process when WindowServer exposes a unique status item owned by that PID.
func clickOwnMenuBarItem(_ app: NSRunningApplication) -> Bool {
    guard CGPreflightPostEventAccess() else { return false }
    let level = Int(CGWindowLevelForKey(.statusWindow))
    let items = windows(of: app.processIdentifier).filter {
        ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == level
    }.compactMap(bounds).filter {
        $0.width >= 12 && $0.width <= 80 && $0.height >= 12 && $0.height <= 40 && $0.minY == 0
    }
    guard items.count == 1 else { return false }
    let point = CGPoint(x: items[0].midX, y: items[0].midY)
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
          let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else { return false }
    down.postToPid(app.processIdentifier)
    up.postToPid(app.processIdentifier)
    return true
}

@MainActor
func verifyFinderRecall(_ app: NSRunningApplication, bundle: URL) async throws {
    let recalled = try await openBundle(bundle, newInstance: false)
    guard recalled.processIdentifier == app.processIdentifier else {
        throw SmokeFailure("Reopening the bundle created a second process.")
    }
    try await requireWindow(app, visible: true)
    print("Finder/Launch Services recall displayed the compact bar in the same running process.")
}

// Never signal a reused PID. Read the live executable directly from the kernel,
// and restrict cleanup to the executable inside the verified temporary bundle.
func ownedProcess(_ pid: pid_t, executable: URL) throws -> Bool {
    guard isRunning(pid) else { return false }
    var bytes = [CChar](repeating: 0, count: 4096)
    let size = bytes.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
    guard size > 0 else {
        if !isRunning(pid) { return false }
        throw SmokeFailure("Cannot identify the executable of the remaining PID.")
    }
    let current = URL(fileURLWithPath: String(cString: bytes)).resolvingSymlinksInPath()
    return current.path == executable.path
}

@MainActor
func terminate(_ app: NSRunningApplication, executable: URL) async throws {
    let pid = app.processIdentifier
    guard try ownedProcess(pid, executable: executable) else { return }
    let requested = app.terminate()
    log("Cleanup requested pid=\(pid) AppKitAccepted=\(requested)")
    for signal in [SIGTERM, SIGKILL] {
        for _ in 0..<10 {
            if try !ownedProcess(pid, executable: executable) { return }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        if try ownedProcess(pid, executable: executable) {
            log("Cleanup of the verified installed executable pid=\(pid) signal=\(signal)")
            _ = kill(pid, signal)
        }
    }
    for _ in 0..<10 {
        if try !ownedProcess(pid, executable: executable) { return }
        try await Task.sleep(nanoseconds: 500_000_000)
    }
    throw SmokeFailure("The verified installed validation instance did not exit.")
}

@MainActor
func validate(_ bundle: URL, login: Bool) async throws {
    guard let executable = Bundle(url: bundle)?.executableURL?.resolvingSymlinksInPath() else {
        throw SmokeFailure("Cannot identify the installed executable.")
    }
    log("Checking installed app launch mode=\(login ? "login" : "normal")")
    let app = try await openBundle(bundle, newInstance: true, login: login)
    do {
        try await requireWindow(app, visible: !login)
        if login {
            print("Login launch with --minimized kept the compact window hidden.")
            try await verifyFinderRecall(app, bundle: bundle)
        } else {
            print("Launch Services opened the compact window in the installed Glance Bar bundle.")
            if clickOwnMenuBarItem(app) {
                try await requireWindow(app, visible: false)
                print("A click on the installed process's menu-bar item hid the compact window.")
                try await verifyFinderRecall(app, bundle: bundle)
            } else {
                print("Menu-bar click pending: event-post access or a unique process-owned status item was unavailable.")
            }
        }
    } catch let observationError {
        log("Window observation failed: " + observationError.localizedDescription)
        do { try await terminate(app, executable: executable) }
        catch { log("Cleanup also failed: " + error.localizedDescription) }
        throw observationError
    }
    try await terminate(app, executable: executable)
}

let bundle = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).resolvingSymlinksInPath()
do {
    try await validate(bundle, login: false)
    try await validate(bundle, login: true)
} catch {
    FileHandle.standardError.write(Data(("Installed macOS check: " + error.localizedDescription + "\n").utf8))
    exit(1)
}
