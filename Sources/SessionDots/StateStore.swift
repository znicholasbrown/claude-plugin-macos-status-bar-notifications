import Foundation
import SessionDotsCore

@MainActor
final class StateStore {
    private let stateDir: URL
    private let config: Config
    private var focusedAt: [String: Date] = [:]
    private var timer: Timer?

    var onChange: (([SessionView]) -> Void)?

    init(stateDir: URL, config: Config) {
        self.stateDir = stateDir
        self.config = config
    }

    func start() {
        try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        // Poll once per second: cheap (dir is tiny) and also re-derives stale/pruned state
        // without needing a file change. (FSEvents is a possible future optimization.)
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    func markSeen(_ id: String) {
        focusedAt[id] = Date()
        refresh()
    }

    func currentRecords() -> [SessionRecord] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: stateDir, includingPropertiesForKeys: nil) else { return [] }
        return urls.filter { $0.pathExtension == "json" }.compactMap { try? StateFile.read($0) }
    }

    private func refresh() {
        let views = projectSessions(
            records: currentRecords(),
            focusedAt: focusedAt,
            now: Date(),
            config: config
        )
        onChange?(views)
    }
}
