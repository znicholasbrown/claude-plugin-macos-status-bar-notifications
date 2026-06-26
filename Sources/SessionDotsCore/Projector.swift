import Foundation

public struct SessionView: Equatable, Sendable {
    public let record: SessionRecord
    public let display: DisplayState

    public init(record: SessionRecord, display: DisplayState) {
        self.record = record
        self.display = display
    }
}

public func projectSessions(
    records: [SessionRecord],
    focusedAt: [String: Date],
    now: Date,
    config: Config
) -> [SessionView] {
    records
        .filter { rec in
            // Prune only stopped-dormant records that haven't updated within the TTL.
            // Fresh dormant / working / needsInput are never pruned by this rule.
            if rec.base == .dormant, rec.dormantKind == .stopped,
               now.timeIntervalSince(rec.updatedAt) > config.staleSessionTTLSeconds {
                return false
            }
            return true
        }
        .sorted { $0.startedAt < $1.startedAt }
        .map { rec in
            SessionView(
                record: rec,
                display: displayState(
                    for: rec,
                    focusedAt: focusedAt[rec.sessionId],
                    now: now,
                    staleAfter: config.staleAfterSeconds
                )
            )
        }
}
