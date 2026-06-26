import AppKit
import SessionDotsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusItemController!
    private var store: StateStore!
    private var focusMonitor: FocusMonitor!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let config = Config.load(from: home.appendingPathComponent(".claude/session-dots/config.json"))
        let stateDir = home.appendingPathComponent(".claude/session-dots/state", isDirectory: true)

        controller = StatusItemController(config: config)
        store = StateStore(stateDir: stateDir, config: config)

        store.onChange = { [weak self] views in self?.controller.update(views) }
        controller.onMarkSeen = { [weak self] id in self?.store.markSeen(id) }
        store.start()
        focusMonitor = FocusMonitor(
            probe: SystemFrontmostProbe(),
            sessionsProvider: { [weak store] in store?.currentRecords() ?? [] }
        )
        focusMonitor.onSeen = { [weak self] id in self?.store.markSeen(id) }
        focusMonitor.start()
    }
}

enum AppMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory) // no Dock icon (matches LSUIElement)
        let delegate = AppDelegate()
        app.delegate = delegate
        // Retain the delegate for the process lifetime.
        objc_setAssociatedObject(app, "sessiondots.delegate", delegate, .OBJC_ASSOCIATION_RETAIN)
        app.run()
    }
}
