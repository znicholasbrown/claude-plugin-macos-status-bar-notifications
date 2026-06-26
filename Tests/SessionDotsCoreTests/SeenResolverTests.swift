import Testing
import Foundation
@testable import SessionDotsCore

@Suite struct SeenResolverTests {
    private func rec(_ id: String, cwd: String, tty: String?, updated: TimeInterval) -> SessionRecord {
        SessionRecord(sessionId: id, base: .dormant, dormantKind: .stopped,
                      updatedAt: Date(timeIntervalSince1970: 1_700_000_000 + updated),
                      startedAt: Date(timeIntervalSince1970: 1_700_000_000),
                      cwd: cwd, tty: tty, termProgram: nil, itermSessionId: nil)
    }

    @Test func testTtyMatchWins() {
        let sessions = [
            rec("a", cwd: "/x/alpha", tty: "/dev/ttys001", updated: 0),
            rec("b", cwd: "/x/beta", tty: "/dev/ttys002", updated: 0),
        ]
        let front = FrontmostInfo(bundleId: "com.apple.Terminal", tty: "/dev/ttys002", windowTitle: nil)
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == "b")
    }

    @Test func testTitleBasenameMatch() {
        let sessions = [rec("a", cwd: "/Users/me/myproj", tty: nil, updated: 0)]
        let front = FrontmostInfo(bundleId: "dev.warp.Warp-Stable", tty: nil, windowTitle: "myproj — claude")
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == "a")
    }

    @Test func testTitleAmbiguityPrefersMostRecent() {
        let sessions = [
            rec("old", cwd: "/Users/me/myproj", tty: nil, updated: 0),
            rec("new", cwd: "/Users/me/myproj", tty: nil, updated: 100),
        ]
        let front = FrontmostInfo(bundleId: "dev.warp.Warp-Stable", tty: nil, windowTitle: "myproj")
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == "new")
    }

    @Test func testNoMatchReturnsNil() {
        let sessions = [rec("a", cwd: "/x/alpha", tty: "/dev/ttys001", updated: 0)]
        let front = FrontmostInfo(bundleId: "com.apple.Terminal", tty: "/dev/ttys999", windowTitle: "")
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == nil)
    }

    // Helper that also sets itermSessionId on the record.
    private func recIterm(_ id: String, cwd: String, tty: String?, itermSessionId: String?, updated: TimeInterval) -> SessionRecord {
        SessionRecord(sessionId: id, base: .dormant, dormantKind: .stopped,
                      updatedAt: Date(timeIntervalSince1970: 1_700_000_000 + updated),
                      startedAt: Date(timeIntervalSince1970: 1_700_000_000),
                      cwd: cwd, tty: tty, termProgram: nil, itermSessionId: itermSessionId)
    }

    // (a) itermSessionId exact match: stored == probed
    @Test func testItermSessionIdExactMatch() {
        let guid = "AAAABBBB-1111-2222-3333-CCCCDDDDEEEE"
        let sessions = [
            recIterm("a", cwd: "/x/alpha", tty: nil, itermSessionId: guid, updated: 0),
            recIterm("b", cwd: "/x/beta",  tty: nil, itermSessionId: "OTHER-GUID",   updated: 0),
        ]
        let front = FrontmostInfo(bundleId: "com.googlecode.iterm2", tty: nil, windowTitle: nil,
                                  itermSessionId: guid)
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == "a")
    }

    // (b) suffix match: stored is "w0t1p0:GUID", frontmost has just "GUID"
    @Test func testItermSessionIdSuffixMatch() {
        let guid = "AAAABBBB-1111-2222-3333-CCCCDDDDEEEE"
        let stored = "w0t1p0:\(guid)"
        let sessions = [
            recIterm("a", cwd: "/x/alpha", tty: nil, itermSessionId: stored, updated: 0),
        ]
        let front = FrontmostInfo(bundleId: "com.googlecode.iterm2", tty: nil, windowTitle: nil,
                                  itermSessionId: guid)
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == "a")
    }

    // (c) tty still wins over a matching itermSessionId
    @Test func testTtyWinsOverItermSessionId() {
        let guid = "AAAABBBB-1111-2222-3333-CCCCDDDDEEEE"
        let sessions = [
            recIterm("tty-match",  cwd: "/x/alpha", tty: "/dev/ttys001", itermSessionId: nil,  updated: 0),
            recIterm("iterm-match",cwd: "/x/beta",  tty: nil,            itermSessionId: guid, updated: 0),
        ]
        // frontmost has both tty matching "tty-match" AND itermSessionId matching "iterm-match"
        let front = FrontmostInfo(bundleId: "com.googlecode.iterm2",
                                  tty: "/dev/ttys001",
                                  windowTitle: nil,
                                  itermSessionId: guid)
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == "tty-match")
    }

    // (d) itermSessionId present but no session matches → falls through to title match
    @Test func testItermSessionIdFallsThroughToTitle() {
        let sessions = [
            recIterm("title-match", cwd: "/Users/me/myproj", tty: nil, itermSessionId: nil, updated: 0),
        ]
        let front = FrontmostInfo(bundleId: "com.googlecode.iterm2",
                                  tty: nil,
                                  windowTitle: "myproj — claude",
                                  itermSessionId: "NO-MATCH-GUID")
        #expect(resolveSeenSession(frontmost: front, sessions: sessions) == "title-match")
    }
}
