import Foundation

public struct ParsedHook: Equatable, Sendable {
    public let sessionId: String
    public let cwd: String
    public let event: HookEvent
    public let termProgram: String?
    public let itermSessionId: String?
}

public enum HookInputError: Error, Equatable {
    case missingField(String)
    case unknownEvent(String)
}

public enum HookInput {
    public static func parse(jsonData: Data, env: [String: String]) throws -> ParsedHook {
        guard let obj = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw HookInputError.missingField("root")
        }
        guard let sessionId = obj["session_id"] as? String else {
            throw HookInputError.missingField("session_id")
        }
        guard let name = obj["hook_event_name"] as? String else {
            throw HookInputError.missingField("hook_event_name")
        }
        let cwd = obj["cwd"] as? String ?? FileManager.default.currentDirectoryPath
        let event = try mapEvent(name: name, obj: obj)
        return ParsedHook(
            sessionId: sessionId,
            cwd: cwd,
            event: event,
            termProgram: env["TERM_PROGRAM"],
            itermSessionId: env["ITERM_SESSION_ID"]
        )
    }

    static func mapEvent(name: String, obj: [String: Any]) throws -> HookEvent {
        switch name {
        case "SessionStart":     return .sessionStart
        case "UserPromptSubmit": return .userPromptSubmit
        case "PreToolUse":       return .preToolUse(toolName: obj["tool_name"] as? String ?? "")
        case "PostToolUse":      return .postToolUse
        case "Notification":     return .notification(kind: obj["notification_type"] as? String ?? "")
        case "Stop":             return .stop
        case "SessionEnd":       return .sessionEnd
        default:                 throw HookInputError.unknownEvent(name)
        }
    }
}
