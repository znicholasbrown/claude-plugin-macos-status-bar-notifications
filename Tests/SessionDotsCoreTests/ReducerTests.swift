import Testing
@testable import SessionDotsCore

@Suite struct ReducerTests {
    @Test func testSessionStartIsFreshDormant() {
        #expect(reduce(.sessionStart) == HookEffect(base: .dormant, dormantKind: .fresh))
    }

    @Test func testUserPromptSubmitIsWorking() {
        #expect(reduce(.userPromptSubmit) == HookEffect(base: .working))
    }

    @Test func testPostToolUseIsWorking() {
        #expect(reduce(.postToolUse) == HookEffect(base: .working))
    }

    @Test func testPreToolUseGenericToolIsWorking() {
        #expect(reduce(.preToolUse(toolName: "Bash")) == HookEffect(base: .working))
    }

    @Test func testPreToolUseAskUserQuestionIsNeedsInput() {
        #expect(reduce(.preToolUse(toolName: "AskUserQuestion")) == HookEffect(base: .needsInput))
    }

    @Test func testKnownNotificationsAreNeedsInput() {
        for kind in ["permission_prompt", "elicitation_dialog", "idle_prompt"] {
            #expect(reduce(.notification(kind: kind)) == HookEffect(base: .needsInput), "kind=\(kind)")
        }
    }

    @Test func testUnknownNotificationIsNoOp() {
        #expect(reduce(.notification(kind: "auth_success")) == nil)
    }

    @Test func testStopIsStoppedDormant() {
        #expect(reduce(.stop) == HookEffect(base: .dormant, dormantKind: .stopped))
    }

    @Test func testSessionEndIsNoOp() {
        #expect(reduce(.sessionEnd) == nil)
    }
}
