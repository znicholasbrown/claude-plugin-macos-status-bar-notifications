import Foundation
import Testing
@testable import SessionDotsCore

@Suite struct HookInputTests {
    private func parse(_ json: String, env: [String: String] = [:]) throws -> ParsedHook {
        try HookInput.parse(jsonData: Data(json.utf8), env: env)
    }

    @Test func testParsesSessionStart() throws {
        let p = try parse(#"{"session_id":"s1","cwd":"/a","hook_event_name":"SessionStart","source":"startup"}"#)
        #expect(p.sessionId == "s1")
        #expect(p.cwd == "/a")
        #expect(p.event == .sessionStart)
    }

    @Test func testParsesPreToolUseWithToolName() throws {
        let p = try parse(#"{"session_id":"s1","cwd":"/a","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}"#)
        #expect(p.event == .preToolUse(toolName: "AskUserQuestion"))
    }

    @Test func testParsesNotificationKind() throws {
        let p = try parse(#"{"session_id":"s1","cwd":"/a","hook_event_name":"Notification","notification_type":"permission_prompt"}"#)
        #expect(p.event == .notification(kind: "permission_prompt"))
    }

    @Test func testParsesStopAndSessionEnd() throws {
        #expect(try parse(#"{"session_id":"s","cwd":"/a","hook_event_name":"Stop"}"#).event == .stop)
        #expect(try parse(#"{"session_id":"s","cwd":"/a","hook_event_name":"SessionEnd"}"#).event == .sessionEnd)
    }

    @Test func testReadsEnvVars() throws {
        let p = try parse(
            #"{"session_id":"s","cwd":"/a","hook_event_name":"Stop"}"#,
            env: ["TERM_PROGRAM": "iTerm.app", "ITERM_SESSION_ID": "w0t1p0"]
        )
        #expect(p.termProgram == "iTerm.app")
        #expect(p.itermSessionId == "w0t1p0")
    }

    @Test func testMissingSessionIdThrows() throws {
        #expect(throws: HookInputError.missingField("session_id")) {
            try parse(#"{"cwd":"/a","hook_event_name":"Stop"}"#)
        }
    }

    @Test func testUnknownEventThrows() throws {
        #expect(throws: HookInputError.unknownEvent("Bogus")) {
            try parse(#"{"session_id":"s","cwd":"/a","hook_event_name":"Bogus"}"#)
        }
    }
}
