import Testing
import Foundation
@testable import SessionDotsCore

@Suite struct ProjectorTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func rec(_ id: String, base: BaseState, dormantKind: DormantKind? = nil,
                     started: TimeInterval, updated: TimeInterval) -> SessionRecord {
        SessionRecord(sessionId: id, base: base, dormantKind: dormantKind,
                      updatedAt: now.addingTimeInterval(updated),
                      startedAt: now.addingTimeInterval(started),
                      cwd: "/a", tty: nil, termProgram: nil, itermSessionId: nil)
    }

    @Test func testSortsByStartedAtAscending() {
        let records = [
            rec("late", base: .working, started: -10, updated: -1),
            rec("early", base: .working, started: -100, updated: -1),
        ]
        let views = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        #expect(views.map { $0.record.sessionId } == ["early", "late"])
    }

    @Test func testPrunesOldStoppedDormant() {
        let records = [
            rec("old", base: .dormant, dormantKind: .stopped, started: -100_000, updated: -90_000),
            rec("recent", base: .dormant, dormantKind: .stopped, started: -100, updated: -50),
        ]
        let views = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        #expect(views.map { $0.record.sessionId } == ["recent"])
    }

    @Test func testKeepsOldFreshDormant() {
        // fresh dormant (just opened, never stopped) is never pruned by the stopped-TTL rule
        let records = [rec("fresh", base: .dormant, dormantKind: .fresh, started: -100_000, updated: -90_000)]
        let views = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        #expect(views.count == 1)
    }

    @Test func testAppliesFocusOverlay() {
        let records = [rec("s", base: .dormant, dormantKind: .stopped, started: -100, updated: -50)]
        let unseen = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        #expect(unseen.first?.display == .dormantUnseen)
        let seen = projectSessions(records: records, focusedAt: ["s": now.addingTimeInterval(-40)], now: now, config: .defaults)
        #expect(seen.first?.display == .dormantSeen)
    }
}
