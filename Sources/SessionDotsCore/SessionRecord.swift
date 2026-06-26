import Foundation

public struct SessionRecord: Codable, Equatable, Sendable {
    public var sessionId: String
    public var base: BaseState
    public var dormantKind: DormantKind?
    public var updatedAt: Date
    public var startedAt: Date
    public var cwd: String
    public var tty: String?
    public var termProgram: String?
    public var itermSessionId: String?

    public init(
        sessionId: String,
        base: BaseState,
        dormantKind: DormantKind?,
        updatedAt: Date,
        startedAt: Date,
        cwd: String,
        tty: String?,
        termProgram: String?,
        itermSessionId: String?
    ) {
        self.sessionId = sessionId
        self.base = base
        self.dormantKind = dormantKind
        self.updatedAt = updatedAt
        self.startedAt = startedAt
        self.cwd = cwd
        self.tty = tty
        self.termProgram = termProgram
        self.itermSessionId = itermSessionId
    }
}
