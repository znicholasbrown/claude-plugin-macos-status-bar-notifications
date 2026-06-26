import AppKit
import ApplicationServices
import SessionDotsCore

@MainActor
protocol FrontmostProbe {
    func current() -> FrontmostInfo?
}

@MainActor
final class SystemFrontmostProbe: FrontmostProbe {
    // Terminal hosts we attempt to map. Others are ignored (no false matches).
    private let terminalBundleIds: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "com.microsoft.VSCode",
    ]

    func current() -> FrontmostInfo? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleId = app.bundleIdentifier,
              terminalBundleIds.contains(bundleId) else { return nil }
        let isITerm = bundleId == "com.googlecode.iterm2"
        return FrontmostInfo(
            bundleId: bundleId,
            tty: tty(for: bundleId),
            windowTitle: focusedWindowTitle(pid: app.processIdentifier),
            itermSessionId: isITerm ? itermUniqueId() : nil
        )
    }

    /// tty of the focused tab — reliable only for Terminal and iTerm2 (AppleScript).
    private func tty(for bundleId: String) -> String? {
        let script: String?
        switch bundleId {
        case "com.apple.Terminal":
            script = "tell application \"Terminal\" to return tty of selected tab of front window"
        case "com.googlecode.iterm2":
            script = "tell application \"iTerm2\" to return tty of current session of current window"
        default:
            script = nil
        }
        guard let source = script, let apple = NSAppleScript(source: source) else { return nil }
        var err: NSDictionary?
        let result = apple.executeAndReturnError(&err)
        if err != nil { return nil }
        let value = result.stringValue
        return (value?.isEmpty == false) ? value : nil
    }

    /// unique id of the focused iTerm2 session (GUID only, no "wNtNpN:" prefix).
    private func itermUniqueId() -> String? {
        let source = "tell application \"iTerm2\" to return unique id of current session of current window"
        guard let apple = NSAppleScript(source: source) else { return nil }
        var err: NSDictionary?
        let result = apple.executeAndReturnError(&err)
        if err != nil { return nil }
        let value = result.stringValue
        return (value?.isEmpty == false) ? value : nil
    }

    /// Focused window title via the Accessibility API (requires Accessibility permission).
    private func focusedWindowTitle(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let windowRef = window,
              CFGetTypeID(windowRef) == AXUIElementGetTypeID() else { return nil }
        let windowEl = windowRef as! AXUIElement   // safe: type-id checked immediately above
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowEl, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }
}
