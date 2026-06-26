import Testing
import Foundation
@testable import SessionDotsCore

@Suite struct DisplayTests {
    private func record(base: BaseState, dormantKind: DormantKind?, updatedAt: Date) -> SessionRecord {
        SessionRecord(sessionId: "s", base: base, dormantKind: dormantKind,
                      updatedAt: updatedAt, startedAt: updatedAt, cwd: "/a",
                      tty: nil, termProgram: nil, itermSessionId: nil)
    }

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func testWorkingFresh() {
        let r = record(base: .working, dormantKind: nil, updatedAt: now.addingTimeInterval(-10))
        #expect(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600) == .working)
    }

    @Test func testWorkingStale() {
        let r = record(base: .working, dormantKind: nil, updatedAt: now.addingTimeInterval(-601))
        #expect(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600) == .workingStale)
    }

    @Test func testNeedsInput() {
        let r = record(base: .needsInput, dormantKind: nil, updatedAt: now)
        #expect(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600) == .needsInput)
    }

    @Test func testFreshDormantIsSeen() {
        let r = record(base: .dormant, dormantKind: .fresh, updatedAt: now)
        #expect(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600) == .dormantSeen)
    }

    @Test func testStoppedDormantUnseenWithoutFocus() {
        let r = record(base: .dormant, dormantKind: .stopped, updatedAt: now)
        #expect(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600) == .dormantUnseen)
    }

    @Test func testStoppedDormantSeenWhenFocusedAfterStop() {
        let r = record(base: .dormant, dormantKind: .stopped, updatedAt: now)
        #expect(displayState(for: r, focusedAt: now.addingTimeInterval(5), now: now, staleAfter: 600) == .dormantSeen)
    }

    @Test func testStoppedDormantStillUnseenWhenFocusBeforeStop() {
        let r = record(base: .dormant, dormantKind: .stopped, updatedAt: now)
        #expect(displayState(for: r, focusedAt: now.addingTimeInterval(-5), now: now, staleAfter: 600) == .dormantUnseen)
    }

    @Test func testAppearanceSeenIsHollow() {
        #expect(!appearance(for: .dormantSeen, config: .defaults).filled)
    }

    @Test func testAppearanceWorkingPulses() {
        #expect(appearance(for: .working, config: .defaults).pulse)
        #expect(!appearance(for: .workingStale, config: .defaults).pulse)
    }

    @Test func testAppearanceNeedsInputColor() {
        #expect(appearance(for: .needsInput, config: .defaults).color == RGBA.hex("#e0b956"))
    }
}
