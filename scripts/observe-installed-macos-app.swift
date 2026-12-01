import AppKit
import CoreGraphics
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func hasVisibleWindow(pid: pid_t) -> Bool {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains { window in
        guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
              let width = bounds["Width"], let height = bounds["Height"] else { return false }
        return width >= 100 && height >= 30
    }
}

let bundle = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).resolvingSymlinksInPath()
let configuration = NSWorkspace.OpenConfiguration()
configuration.createsNewApplicationInstance = true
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
    fail("Launch Services returned a different installation.")
}
let pid = app.processIdentifier
var observed = false
for _ in 0..<45 {
    if app.isTerminated { break }
    if hasVisibleWindow(pid: pid) {
        try await Task.sleep(nanoseconds: 3_000_000_000)
        observed = !app.isTerminated && hasVisibleWindow(pid: pid)
        break
    }
    try await Task.sleep(nanoseconds: 1_000_000_000)
}
if !app.isTerminated {
    app.terminate()
    for _ in 0..<10 where !app.isTerminated { try await Task.sleep(nanoseconds: 500_000_000) }
    if !app.isTerminated {
        app.forceTerminate()
        for _ in 0..<10 where !app.isTerminated { try await Task.sleep(nanoseconds: 500_000_000) }
    }
}
guard app.isTerminated else { fail("The installed validation instance did not exit.") }
guard observed else { fail("No stable on-screen window was observed for the installed bundle.") }
print("Launch Services started the installed Glance Bar bundle (PID \(pid)). Its window stayed on screen and the instance exited.")
