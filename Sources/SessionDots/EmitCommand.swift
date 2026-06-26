import AppKit
import Foundation
import SessionDotsCore

enum EmitCommand {
    static var stateDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/session-dots/state", isDirectory: true)
    }

    static func run() {
        // Read all of stdin (the hook JSON). Never write stdout; never fail the session.
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let parsed = try? HookInput.parse(jsonData: data, env: ProcessInfo.processInfo.environment) else {
            exit(0)
        }

        let url = stateDir.appendingPathComponent("\(sanitize(parsed.sessionId)).json")

        if parsed.event == .sessionEnd {
            StateFile.delete(url)
            launchGUI()
            exit(0)
        }

        guard let effect = reduce(parsed.event) else {
            exit(0) // unknown notification etc. — nothing to write
        }

        let now = Date()
        let existing = try? StateFile.read(url)
        let record = SessionRecord(
            sessionId: parsed.sessionId,
            base: effect.base,
            dormantKind: effect.dormantKind,
            updatedAt: now,
            startedAt: (parsed.event == .sessionStart ? now : existing?.startedAt) ?? now,
            cwd: parsed.cwd,
            tty: currentTTY() ?? existing?.tty,
            termProgram: parsed.termProgram ?? existing?.termProgram,
            itermSessionId: parsed.itermSessionId ?? existing?.itermSessionId
        )
        try? StateFile.write(record, to: url)
        launchGUI()
        exit(0)
    }

    /// session_id can theoretically contain a slash; keep the filename flat.
    static func sanitize(_ id: String) -> String {
        id.replacingOccurrences(of: "/", with: "_")
    }

    /// Controlling terminal of this process (shared with the Claude Code session),
    /// resolved via /dev/tty so it works even though stdin is a pipe.
    static func currentTTY() -> String? {
        let fd = open("/dev/tty", O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard ttyname_r(fd, &buf, buf.count) == 0 else { return nil }
        return String(decoding: buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Launch the GUI via LaunchServices. Skips launch if the app is already running.
    /// `-g` keeps it backgrounded; fire-and-forget (no waitUntilExit).
    static func launchGUI() {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "io.prefect.sessiondots").isEmpty else {
            return
        }
        let bundleURL = Bundle.main.bundleURL // .../SessionDots.app when run from inside the bundle
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-g", bundleURL.path, "--args", "run"]
        try? p.run()
    }
}
