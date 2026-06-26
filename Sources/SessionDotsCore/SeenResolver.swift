import Foundation

public struct FrontmostInfo: Equatable, Sendable {
    public let bundleId: String
    public let tty: String?
    public let windowTitle: String?
    public let itermSessionId: String?

    public init(bundleId: String, tty: String?, windowTitle: String?, itermSessionId: String? = nil) {
        self.bundleId = bundleId
        self.tty = tty
        self.windowTitle = windowTitle
        self.itermSessionId = itermSessionId
    }
}

public func resolveSeenSession(frontmost: FrontmostInfo, sessions: [SessionRecord]) -> String? {
    // 1. Exact tty match (reliable; Apple Terminal / iTerm2 via AppleScript).
    if let tty = frontmost.tty, !tty.isEmpty,
       let match = sessions.first(where: { $0.tty == tty }) {
        return match.sessionId
    }
    // 2. iTerm2 session id match: stored as "w0t1p0:GUID", probed as "GUID".
    if let probed = frontmost.itermSessionId, !probed.isEmpty,
       let match = sessions.first(where: { rec in
           guard let stored = rec.itermSessionId else { return false }
           return stored == probed || stored.hasSuffix(":" + probed)
       }) {
        return match.sessionId
    }
    // 3. Window-title contains the cwd or its last path component (best-effort).
    if let title = frontmost.windowTitle, !title.isEmpty {
        let candidates = sessions.filter { rec in
            title.contains(rec.cwd) || title.contains((rec.cwd as NSString).lastPathComponent)
        }
        return candidates.max(by: { $0.updatedAt < $1.updatedAt })?.sessionId
    }
    return nil
}
