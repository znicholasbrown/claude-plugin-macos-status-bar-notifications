import Foundation

public enum BaseState: String, Codable, Equatable, Sendable {
    case working
    case needsInput
    case dormant
}

public enum DormantKind: String, Codable, Equatable, Sendable {
    case fresh    // entered dormant from SessionStart — user is present, treat as seen
    case stopped  // entered dormant from Stop — may be unseen until focused
}

public enum HookEvent: Equatable, Sendable {
    case sessionStart
    case userPromptSubmit
    case preToolUse(toolName: String)
    case postToolUse
    case notification(kind: String)
    case stop
    case sessionEnd
}

public struct HookEffect: Equatable, Sendable {
    public let base: BaseState
    public let dormantKind: DormantKind?

    public init(base: BaseState, dormantKind: DormantKind? = nil) {
        self.base = base
        self.dormantKind = dormantKind
    }
}

/// Pure, stateless map from a hook event to the base state it implies.
/// Returns nil when the event implies no state write (unknown notification).
/// `.sessionEnd` must NOT be passed here — the caller deletes the record instead.
public func reduce(_ event: HookEvent) -> HookEffect? {
    switch event {
    case .sessionStart:
        return HookEffect(base: .dormant, dormantKind: .fresh)
    case .userPromptSubmit, .postToolUse:
        return HookEffect(base: .working)
    case .preToolUse(let toolName):
        return HookEffect(base: toolName == "AskUserQuestion" ? .needsInput : .working)
    case .notification(let kind):
        switch kind {
        case "permission_prompt", "elicitation_dialog", "idle_prompt":
            return HookEffect(base: .needsInput)
        default:
            return nil
        }
    case .stop:
        return HookEffect(base: .dormant, dormantKind: .stopped)
    case .sessionEnd:
        return nil
    }
}
