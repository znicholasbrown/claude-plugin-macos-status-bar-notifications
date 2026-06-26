import AppKit
import ApplicationServices
import SessionDotsCore

@MainActor
final class FocusMonitor {
    private let probe: FrontmostProbe
    private let sessionsProvider: () -> [SessionRecord]
    var onSeen: ((String) -> Void)?

    init(probe: FrontmostProbe, sessionsProvider: @escaping () -> [SessionRecord]) {
        self.probe = probe
        self.sessionsProvider = sessionsProvider
    }

    func start() {
        // Prompt for Accessibility permission once (needed for window-title probing).
        // Use the string literal to avoid Swift 6 shared-mutable-state warning on
        // the C extern kAXTrustedCheckOptionPrompt.
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appActivated),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    @objc private func appActivated() {
        guard let info = probe.current() else { return }
        if let id = resolveSeenSession(frontmost: info, sessions: sessionsProvider()) {
            onSeen?(id)
        }
    }
}
