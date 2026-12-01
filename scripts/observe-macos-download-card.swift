import AppKit
import ApplicationServices
import Foundation
import ScreenCaptureKit
import Vision

struct ObservationError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func stringAttribute(_ item: AXUIElement, _ key: String) -> String? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item, key as CFString, &result) == .success else { return nil }
    return result as? String
}

func children(_ item: AXUIElement, _ key: String) -> [AXUIElement] {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item, key as CFString, &result) == .success else { return [] }
    return result as? [AXUIElement] ?? []
}

func accessibilityLabels(_ pid: pid_t) throws -> [String] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.5)
    var queue = children(app, kAXWindowsAttribute)
    var seen: [AXUIElement] = []
    var labels: [String] = []
    while let item = queue.popLast() {
        guard !seen.contains(where: { CFEqual($0, item) }) else { continue }
        seen.append(item)
        guard seen.count <= 400 else { throw ObservationError("Unexpectedly large app window accessibility tree.") }
        let attributes = [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].compactMap { stringAttribute(item, $0) }
        if stringAttribute(item, kAXRoleAttribute) == kAXButtonRole &&
            attributes.contains(where: { ["Pause", "Resume", "Cancel", "暂停", "继续", "取消"].contains($0) }) {
            throw ObservationError("A download control is exposed by the read-only card.")
        }
        labels.append(contentsOf: attributes)
        queue.append(contentsOf: children(item, kAXChildrenAttribute))
    }
    return labels
}

// Capture only the verified process's visible compact window. No desktop
// capture or system privacy prompt is requested.
@available(macOS 14.0, *)
func visualLabels(_ pid: pid_t) async throws -> [String] {
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    guard let window = content.windows.first(where: {
        $0.owningApplication?.processID == pid && abs($0.frame.width - 303) <= 1 && abs($0.frame.height - 64) <= 1
    }) else { return [] }
    let configuration = SCStreamConfiguration()
    configuration.width = 606
    configuration.height = 128
    configuration.showsCursor = false
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US", "zh-Hans"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
}

func matches(_ expected: String, labels: [String]) throws -> Bool {
    let view = labels.joined(separator: "\n").lowercased()
    if view.contains("glance-test-") { throw ObservationError("A private fixture filename appeared on the card.") }
    switch expected {
    case "resident": return view.contains("cpu") && (view.contains("memory") || view.contains("内存"))
    case "one": return view.contains("downloading") && !view.contains("2 downloads")
    case "two": return view.contains("2 downloads")
    case "ended": return view.contains("download ended") && !view.contains("download complete")
    default: throw ObservationError("Unknown expected card.")
    }
}

@main
struct InstalledDownloadCard {
    static func main() async {
        do {
            let args = CommandLine.arguments
            guard args.count == 4, let pid = Int32(args[1]) else { throw ObservationError("Expected PID, bundle and target card.") }
            let bundle = URL(fileURLWithPath: args[2]).resolvingSymlinksInPath()
            let expected = args[3]
            let ax = AXIsProcessTrusted()
            let capture = CGPreflightScreenCaptureAccess()
            guard ax || capture else {
                throw ObservationError("No existing accessibility or screen capture permission on this desktop.")
            }
            let deadline = Date().addingTimeInterval(28)
            var lastMethod = ""
            var consecutive = 0
            while Date() < deadline {
                guard let app = NSRunningApplication(processIdentifier: pid), app.bundleURL?.resolvingSymlinksInPath().path == bundle.path else {
                    throw ObservationError("The verified installed process no longer owns the bundle.")
                }
                var matched = ""
                if ax, try matches(expected, labels: accessibilityLabels(pid)) {
                    matched = "accessibility"
                } else if capture, #available(macOS 14.0, *),
                          try matches(expected, labels: await visualLabels(pid)) {
                    matched = "window OCR"
                }
                consecutive = !matched.isEmpty && matched == lastMethod ? consecutive + 1 : (matched.isEmpty ? 0 : 1)
                lastMethod = matched
                if consecutive >= 2 {
                    print("Installed card \(expected) verified using \(matched) on PID \(pid).")
                    return
                }
                try await Task.sleep(nanoseconds: 350_000_000)
            }
            throw ObservationError("Expected \(expected) card was not visible within 28 seconds (accessibility=\(ax), capture=\(capture)).")
        } catch {
            FileHandle.standardError.write(Data(("Installed card check: " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
