# SessionDots Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native macOS menu-bar app that shows one colored dot per active Claude Code session (working / needs-input / dormant-unseen / dormant-seen), distributed as a Claude Code plugin that bundles both the hooks and the compiled app.

**Architecture:** Hooks invoke a single Swift binary in `emit` mode that writes a per-session JSON state file under `~/.claude/session-dots/state/`. The same binary in GUI mode (`run`) polls that directory, renders dots in an `NSStatusItem`, and uses macOS frontmost-window detection to flip dormant sessions from *unseen* to *seen*. All pure logic lives in a `SessionDotsCore` library (unit-tested); OS-coupled code lives in the `SessionDots` executable (verified manually).

**Tech Stack:** Swift 6 / Swift Package Manager, AppKit (`NSStatusItem`, `NSPopover`, `NSWorkspace`), SwiftUI (popover content), Accessibility API + AppleScript (focus detection), XCTest.

## Global Constraints

- **Platform:** macOS 14+. `swift-tools-version: 6.0`. Build the app with `swift build`. Full Xcode is NOT installed — Command Line Tools only.
- **Testing framework — IMPORTANT (resolved during Task 1):** CLT has **no XCTest**, so all tests use the **Swift Testing** framework (`import Testing`, `@Suite struct`, `@Test func`, `#expect(...)`), NOT XCTest. CLT also keeps Swift Testing off the default path, so tests run via **`./scripts/test.sh`** (a wrapper that passes the needed `-F`/`-rpath` flags) — plain `swift test` will NOT run the suite. The test blocks in Tasks 2–8 below are written in XCTest style; translate each to Swift Testing using this mapping, and follow `Tests/SessionDotsCoreTests/ReducerTests.swift` (already implemented in Task 1) as the canonical example:
  - `import XCTest` + `@testable import M` → `import Testing` + `@testable import M`
  - `final class FooTests: XCTestCase { func testBar() {…} }` → `@Suite struct FooTests { @Test func testBar() {…} }`
  - `XCTAssertEqual(a, b)` → `#expect(a == b)`; `XCTAssertEqual(a, b, accuracy: t)` → `#expect(abs(a - b) < t)`
  - `XCTAssertNil(a)` → `#expect(a == nil)`; `XCTAssertTrue(a)` → `#expect(a)`; `XCTAssertFalse(a)` → `#expect(!a)`
  - `XCTAssertThrowsError(try f()) { XCTAssertEqual($0 as? E, .x) }` → `#expect(throws: E.x) { try f() }`
  - test helper methods that `throws` stay the same; mark a `@Test func` `throws` when it uses `try`.
  Run a single task's tests with `./scripts/test.sh --filter FooTests`.
- **Two targets:** `SessionDotsCore` (library, all pure logic + unit tests) and `SessionDots` (executable, IO + GUI). Tests only ever depend on `SessionDotsCore`. `Package.swift` test target stays plain (no baked framework flags — they cause a silent false pass; the wrapper carries them).
- **Bundle identifier (must be identical everywhere):** `io.prefect.sessiondots`.
- **State directory:** `~/.claude/session-dots/state/` (one `<session_id>.json` per session).
- **Config file:** `~/.claude/session-dots/config.json` (absent → built-in defaults).
- **Default colors:** working `#3b82f6`, needs-input `#e0b956`, dormant-unseen `#58c142`, dormant-seen `#8a8a8a`.
- **Defaults:** `staleAfterSeconds = 600`, `maxDots = 8`, `staleSessionTTLSeconds = 86400`.
- **`emit` must never break a session:** always `exit(0)`, never write to stdout, swallow all errors.
- **Committing:** Per the user's standing instruction, do NOT run `git commit`/`git push` automatically. Each task ends with a suggested commit command marked **(you run)** — the implementer stops there and leaves the commit to the user.

---

## File Structure

```
ai-desktop-notifications/
  Package.swift
  .gitignore
  Resources/
    Info.plist                          # app bundle plist (LSUIElement, bundle id)
  Sources/
    SessionDotsCore/                    # LIBRARY — pure, unit-tested
      Reducer.swift                     # HookEvent, HookEffect, reduce()
      SessionRecord.swift               # on-disk record + BaseState/DormantKind
      StateFile.swift                   # atomic read/write/delete
      HookInput.swift                   # parse hook stdin JSON + env -> ParsedHook
      Config.swift                      # RGBA, Config, defaults, load()
      Display.swift                     # DisplayState, DotAppearance, displayState(), appearance()
      Projector.swift                   # SessionView, projectSessions() (sort + prune + overlay)
      SeenResolver.swift                # FrontmostInfo, resolveSeenSession()
    SessionDots/                        # EXECUTABLE — IO + GUI, verified manually
      main.swift                        # argv dispatch: emit vs run
      EmitCommand.swift                 # stdin -> parse -> reduce -> StateFile; launch GUI
      AppMain.swift                     # NSApplication bootstrap + AppDelegate wiring
      StateStore.swift                  # 1s polling of state dir -> projectSessions -> callback
      StatusItemController.swift        # NSStatusItem + dot image rendering + popover
      SessionListView.swift             # SwiftUI popover content
      FocusMonitor.swift                # NSWorkspace activation -> resolver -> markSeen
      TerminalProbes.swift              # FrontmostProbe impl (AppleScript tty + AX title)
  Tests/
    SessionDotsCoreTests/
      ReducerTests.swift
      StateFileTests.swift
      HookInputTests.swift
      ConfigTests.swift
      DisplayTests.swift
      ProjectorTests.swift
      SeenResolverTests.swift
  plugin/
    .claude-plugin/plugin.json
    hooks/hooks.json
    bin/                                # SessionDots.app dropped here by build script
  scripts/
    build-app.sh
```

---

### Task 1: Project scaffold + reducer

Sets up the SwiftPM project (git, two targets, test target) and the pure hook-event reducer.

**Files:**
- Create: `Package.swift`, `.gitignore`
- Create: `Sources/SessionDotsCore/Reducer.swift`
- Create: `Sources/SessionDots/main.swift` (temporary stub so the executable compiles)
- Test: `Tests/SessionDotsCoreTests/ReducerTests.swift`

**Interfaces:**
- Produces: `enum BaseState { working, needsInput, dormant }`; `enum DormantKind { fresh, stopped }`; `enum HookEvent` (cases: `sessionStart`, `userPromptSubmit`, `preToolUse(toolName:)`, `postToolUse`, `notification(kind:)`, `stop`, `sessionEnd`); `struct HookEffect { base: BaseState; dormantKind: DormantKind? }`; `func reduce(_ event: HookEvent) -> HookEffect?` (nil = no state write; `.sessionEnd` must not be passed in).

- [ ] **Step 1: Initialize git and create `.gitignore`**

```bash
cd /Users/nicholas/projects/personal/ai-desktop-notifications
git init
```

Create `.gitignore`:

```
.build/
.DS_Store
*.xcodeproj
plugin/bin/
```

- [ ] **Step 2: Create `Package.swift`**

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SessionDots",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "SessionDotsCore"),
        .executableTarget(
            name: "SessionDots",
            dependencies: ["SessionDotsCore"]
        ),
        .testTarget(
            name: "SessionDotsCoreTests",
            dependencies: ["SessionDotsCore"]
        ),
    ]
)
```

- [ ] **Step 3: Create the executable stub so the package builds**

`Sources/SessionDots/main.swift`:

```swift
import Foundation

// Replaced in Task 4 with real argv dispatch.
print("SessionDots")
```

- [ ] **Step 4: Write the failing test**

`Tests/SessionDotsCoreTests/ReducerTests.swift`:

```swift
import XCTest
@testable import SessionDotsCore

final class ReducerTests: XCTestCase {
    func testSessionStartIsFreshDormant() {
        XCTAssertEqual(reduce(.sessionStart), HookEffect(base: .dormant, dormantKind: .fresh))
    }

    func testUserPromptSubmitIsWorking() {
        XCTAssertEqual(reduce(.userPromptSubmit), HookEffect(base: .working))
    }

    func testPostToolUseIsWorking() {
        XCTAssertEqual(reduce(.postToolUse), HookEffect(base: .working))
    }

    func testPreToolUseGenericToolIsWorking() {
        XCTAssertEqual(reduce(.preToolUse(toolName: "Bash")), HookEffect(base: .working))
    }

    func testPreToolUseAskUserQuestionIsNeedsInput() {
        XCTAssertEqual(reduce(.preToolUse(toolName: "AskUserQuestion")), HookEffect(base: .needsInput))
    }

    func testKnownNotificationsAreNeedsInput() {
        for kind in ["permission_prompt", "elicitation_dialog", "idle_prompt"] {
            XCTAssertEqual(reduce(.notification(kind: kind)), HookEffect(base: .needsInput), "kind=\(kind)")
        }
    }

    func testUnknownNotificationIsNoOp() {
        XCTAssertNil(reduce(.notification(kind: "auth_success")))
    }

    func testStopIsStoppedDormant() {
        XCTAssertEqual(reduce(.stop), HookEffect(base: .dormant, dormantKind: .stopped))
    }

    func testSessionEndIsNoOp() {
        XCTAssertNil(reduce(.sessionEnd))
    }
}
```

- [ ] **Step 5: Run the test to verify it fails**

Run: `swift test --filter ReducerTests`
Expected: compile failure — `cannot find 'reduce' in scope` / unknown types `HookEffect`, `HookEvent`.

- [ ] **Step 6: Implement the reducer**

`Sources/SessionDotsCore/Reducer.swift`:

```swift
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
```

- [ ] **Step 7: Run the test to verify it passes**

Run: `swift test --filter ReducerTests`
Expected: PASS (9 tests).

- [ ] **Step 8: Commit (you run)**

```bash
git add -A
git commit -m "feat: project scaffold + hook-event reducer"
```

---

### Task 2: SessionRecord + StateFile

The on-disk per-session record and atomic file IO.

**Files:**
- Create: `Sources/SessionDotsCore/SessionRecord.swift`
- Create: `Sources/SessionDotsCore/StateFile.swift`
- Test: `Tests/SessionDotsCoreTests/StateFileTests.swift`

**Interfaces:**
- Consumes: `BaseState`, `DormantKind` (Task 1).
- Produces: `struct SessionRecord` (fields: `sessionId: String`, `base: BaseState`, `dormantKind: DormantKind?`, `updatedAt: Date`, `startedAt: Date`, `cwd: String`, `tty: String?`, `termProgram: String?`, `itermSessionId: String?`); `enum StateFile` with `read(_ url: URL) throws -> SessionRecord`, `write(_ record: SessionRecord, to url: URL) throws`, `delete(_ url: URL)`.

- [ ] **Step 1: Write the failing test**

`Tests/SessionDotsCoreTests/StateFileTests.swift`:

```swift
import XCTest
@testable import SessionDotsCore

final class StateFileTests: XCTestCase {
    private func tempDir() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func sample() -> SessionRecord {
        // whole-second dates so ISO8601 round-trips exactly
        SessionRecord(
            sessionId: "abc-123",
            base: .working,
            dormantKind: nil,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            startedAt: Date(timeIntervalSince1970: 1_699_999_000),
            cwd: "/Users/me/proj",
            tty: "/dev/ttys003",
            termProgram: "WarpTerminal",
            itermSessionId: nil
        )
    }

    func testWriteThenReadRoundTrips() throws {
        let url = tempDir().appendingPathComponent("s.json")
        let rec = sample()
        try StateFile.write(rec, to: url)
        let back = try StateFile.read(url)
        XCTAssertEqual(rec, back)
    }

    func testWriteOverwritesExisting() throws {
        let url = tempDir().appendingPathComponent("s.json")
        try StateFile.write(sample(), to: url)
        var updated = sample()
        updated.base = .dormant
        updated.dormantKind = .stopped
        try StateFile.write(updated, to: url)
        XCTAssertEqual(try StateFile.read(url).base, .dormant)
        XCTAssertEqual(try StateFile.read(url).dormantKind, .stopped)
    }

    func testWriteCreatesMissingDirectory() throws {
        let url = tempDir().appendingPathComponent("nested/dir/s.json")
        try StateFile.write(sample(), to: url)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testDeleteRemovesFile() throws {
        let url = tempDir().appendingPathComponent("s.json")
        try StateFile.write(sample(), to: url)
        StateFile.delete(url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter StateFileTests`
Expected: compile failure — unknown types `SessionRecord`, `StateFile`.

- [ ] **Step 3: Implement `SessionRecord`**

`Sources/SessionDotsCore/SessionRecord.swift`:

```swift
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
```

- [ ] **Step 4: Implement `StateFile`**

`Sources/SessionDotsCore/StateFile.swift`:

```swift
import Foundation

public enum StateFile {
    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public static func read(_ url: URL) throws -> SessionRecord {
        let data = try Data(contentsOf: url)
        return try decoder().decode(SessionRecord.self, from: data)
    }

    /// Atomic write: encode to a temp file in the same directory, then rename.
    public static func write(_ record: SessionRecord, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encoder().encode(record)
        let tmp = dir.appendingPathComponent(".\(UUID().uuidString).tmp")
        try data.write(to: tmp)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: url)
        }
    }

    public static func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter StateFileTests`
Expected: PASS (4 tests).

- [ ] **Step 6: Commit (you run)**

```bash
git add -A
git commit -m "feat: SessionRecord + atomic StateFile IO"
```

---

### Task 3: Hook input parsing

Translate raw hook stdin JSON + environment into a `ParsedHook`.

**Files:**
- Create: `Sources/SessionDotsCore/HookInput.swift`
- Test: `Tests/SessionDotsCoreTests/HookInputTests.swift`

**Interfaces:**
- Consumes: `HookEvent` (Task 1).
- Produces: `struct ParsedHook { sessionId: String; cwd: String; event: HookEvent; termProgram: String?; itermSessionId: String? }`; `enum HookInputError: Error { case missingField(String); case unknownEvent(String) }`; `enum HookInput` with `static func parse(jsonData: Data, env: [String: String]) throws -> ParsedHook`.

- [ ] **Step 1: Write the failing test**

`Tests/SessionDotsCoreTests/HookInputTests.swift`:

```swift
import XCTest
@testable import SessionDotsCore

final class HookInputTests: XCTestCase {
    private func parse(_ json: String, env: [String: String] = [:]) throws -> ParsedHook {
        try HookInput.parse(jsonData: Data(json.utf8), env: env)
    }

    func testParsesSessionStart() throws {
        let p = try parse(#"{"session_id":"s1","cwd":"/a","hook_event_name":"SessionStart","source":"startup"}"#)
        XCTAssertEqual(p.sessionId, "s1")
        XCTAssertEqual(p.cwd, "/a")
        XCTAssertEqual(p.event, .sessionStart)
    }

    func testParsesPreToolUseWithToolName() throws {
        let p = try parse(#"{"session_id":"s1","cwd":"/a","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}"#)
        XCTAssertEqual(p.event, .preToolUse(toolName: "AskUserQuestion"))
    }

    func testParsesNotificationKind() throws {
        let p = try parse(#"{"session_id":"s1","cwd":"/a","hook_event_name":"Notification","notification_type":"permission_prompt"}"#)
        XCTAssertEqual(p.event, .notification(kind: "permission_prompt"))
    }

    func testParsesStopAndSessionEnd() throws {
        XCTAssertEqual(try parse(#"{"session_id":"s","cwd":"/a","hook_event_name":"Stop"}"#).event, .stop)
        XCTAssertEqual(try parse(#"{"session_id":"s","cwd":"/a","hook_event_name":"SessionEnd"}"#).event, .sessionEnd)
    }

    func testReadsEnvVars() throws {
        let p = try parse(
            #"{"session_id":"s","cwd":"/a","hook_event_name":"Stop"}"#,
            env: ["TERM_PROGRAM": "iTerm.app", "ITERM_SESSION_ID": "w0t1p0"]
        )
        XCTAssertEqual(p.termProgram, "iTerm.app")
        XCTAssertEqual(p.itermSessionId, "w0t1p0")
    }

    func testMissingSessionIdThrows() {
        XCTAssertThrowsError(try parse(#"{"cwd":"/a","hook_event_name":"Stop"}"#)) { error in
            XCTAssertEqual(error as? HookInputError, .missingField("session_id"))
        }
    }

    func testUnknownEventThrows() {
        XCTAssertThrowsError(try parse(#"{"session_id":"s","cwd":"/a","hook_event_name":"Bogus"}"#)) { error in
            XCTAssertEqual(error as? HookInputError, .unknownEvent("Bogus"))
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter HookInputTests`
Expected: compile failure — unknown `ParsedHook`, `HookInput`, `HookInputError`.

- [ ] **Step 3: Implement `HookInput`**

`Sources/SessionDotsCore/HookInput.swift`:

```swift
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
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter HookInputTests`
Expected: PASS (7 tests).

- [ ] **Step 5: Commit (you run)**

```bash
git add -A
git commit -m "feat: parse hook stdin JSON + env into ParsedHook"
```

---

### Task 4: Emit command + argv dispatch

Wire the hook entrypoint: read stdin, parse, reduce, write/delete the state file, launch the GUI. Verified manually (IO-coupled).

**Files:**
- Create: `Sources/SessionDots/EmitCommand.swift`
- Modify: `Sources/SessionDots/main.swift` (replace the stub)

**Interfaces:**
- Consumes: `HookInput`, `reduce`, `StateFile`, `SessionRecord` (Tasks 1–3).
- Produces: `enum EmitCommand { static func run() }`; `main.swift` dispatches argv `"emit"` → `EmitCommand.run()`, anything else → `AppMain.main()` (defined in Task 9 — until then, dispatch to a stub).

- [ ] **Step 1: Implement `EmitCommand`**

`Sources/SessionDots/EmitCommand.swift`:

```swift
import Foundation
import SessionDotsCore

enum EmitCommand {
    static var stateDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/session-dots/state", isDirectory: true)
    }

    static func run() {
        // Read all of stdin (the hook JSON). Never write stdout; never fail the session.
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let parsed = try? HookInput.parse(jsonData: data, env: ProcessInfo.processInfo.environment) else {
            exit(0)
        }

        let url = stateDir.appendingPathComponent("\(sanitize(parsed.sessionId)).json")

        if parsed.event == .sessionEnd {
            StateFile.delete(url)
            launchGUI()
            exit(0)
        }

        guard let effect = reduce(parsed.event) else {
            exit(0) // unknown notification etc. — nothing to write
        }

        let now = Date()
        let existing = try? StateFile.read(url)
        let record = SessionRecord(
            sessionId: parsed.sessionId,
            base: effect.base,
            dormantKind: effect.dormantKind,
            updatedAt: now,
            startedAt: (parsed.event == .sessionStart ? now : existing?.startedAt) ?? now,
            cwd: parsed.cwd,
            tty: currentTTY() ?? existing?.tty,
            termProgram: parsed.termProgram ?? existing?.termProgram,
            itermSessionId: parsed.itermSessionId ?? existing?.itermSessionId
        )
        try? StateFile.write(record, to: url)
        launchGUI()
        exit(0)
    }

    /// session_id can theoretically contain a slash; keep the filename flat.
    static func sanitize(_ id: String) -> String {
        id.replacingOccurrences(of: "/", with: "_")
    }

    /// Controlling terminal of this process (shared with the Claude Code session),
    /// resolved via /dev/tty so it works even though stdin is a pipe.
    static func currentTTY() -> String? {
        let fd = open("/dev/tty", O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard ttyname_r(fd, &buf, buf.count) == 0 else { return nil }
        return String(cString: buf)
    }

    /// Launch the GUI via LaunchServices. macOS treats the .app as single-instance,
    /// so repeated calls just no-op if it's already running. `-g` keeps it backgrounded.
    static func launchGUI() {
        let bundleURL = Bundle.main.bundleURL // .../SessionDots.app when run from inside the bundle
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-g", bundleURL.path, "--args", "run"]
        try? p.run()
        p.waitUntilExit()
    }
}
```

- [ ] **Step 2: Replace `main.swift` with argv dispatch**

`Sources/SessionDots/main.swift`:

```swift
import Foundation

switch CommandLine.arguments.dropFirst().first {
case "emit":
    EmitCommand.run()
default:
    // GUI mode ("run" or no argument). AppMain is defined in Task 9.
    AppMain.main()
}
```

- [ ] **Step 3: Add a temporary `AppMain` stub so the executable links**

Create `Sources/SessionDots/AppMain.swift` (fully implemented in Task 9):

```swift
import Foundation

enum AppMain {
    static func main() {
        // Replaced in Task 9 with the real NSApplication bootstrap.
        print("SessionDots GUI stub")
    }
}
```

- [ ] **Step 4: Build, then manually verify emit writes a state file**

Run:

```bash
swift build
echo '{"session_id":"manual-test","cwd":"/tmp/demo","hook_event_name":"Stop"}' \
  | .build/debug/SessionDots emit
cat ~/.claude/session-dots/state/manual-test.json
```

Expected: a JSON file printed with `"base":"dormant"`, `"dormantKind":"stopped"`, `"cwd":"/tmp/demo"`. (The `open` launch will fail harmlessly because there is no `.app` bundle yet — `emit` still exits 0 and writes the file.)

- [ ] **Step 5: Verify SessionEnd deletes the file**

Run:

```bash
echo '{"session_id":"manual-test","cwd":"/tmp/demo","hook_event_name":"SessionEnd"}' \
  | .build/debug/SessionDots emit
test ! -f ~/.claude/session-dots/state/manual-test.json && echo "DELETED OK"
```

Expected: prints `DELETED OK`.

- [ ] **Step 6: Commit (you run)**

```bash
git add -A
git commit -m "feat: emit command (stdin -> state file) + argv dispatch"
```

---

### Task 5: Config

Colors, thresholds, and loading from `config.json`.

**Files:**
- Create: `Sources/SessionDotsCore/Config.swift`
- Test: `Tests/SessionDotsCoreTests/ConfigTests.swift`

**Interfaces:**
- Produces: `struct RGBA { red, green, blue, alpha: Double }` with `static func hex(_:) -> RGBA` and `func dimmed(_ factor: Double = 0.4) -> RGBA`; `struct Config` (fields: `workingColor, needsInputColor, dormantUnseenColor, dormantSeenColor: RGBA`, `staleAfterSeconds: Double`, `maxDots: Int`, `staleSessionTTLSeconds: Double`) with `static let defaults` and `static func load(from url: URL) -> Config`.

- [ ] **Step 1: Write the failing test**

`Tests/SessionDotsCoreTests/ConfigTests.swift`:

```swift
import XCTest
@testable import SessionDotsCore

final class ConfigTests: XCTestCase {
    func testHexParsing() {
        let c = RGBA.hex("#3b82f6")
        XCTAssertEqual(c.red, 0x3b / 255.0, accuracy: 0.001)
        XCTAssertEqual(c.green, 0x82 / 255.0, accuracy: 0.001)
        XCTAssertEqual(c.blue, 0xf6 / 255.0, accuracy: 0.001)
        XCTAssertEqual(c.alpha, 1.0, accuracy: 0.001)
    }

    func testDimmedReducesAlpha() {
        XCTAssertEqual(RGBA.hex("#ffffff").dimmed(0.4).alpha, 0.4, accuracy: 0.001)
    }

    func testDefaults() {
        let d = Config.defaults
        XCTAssertEqual(d.maxDots, 8)
        XCTAssertEqual(d.staleAfterSeconds, 600)
        XCTAssertEqual(d.staleSessionTTLSeconds, 86_400)
        XCTAssertEqual(d.needsInputColor, RGBA.hex("#e0b956"))
    }

    func testLoadMissingFileReturnsDefaults() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID()).json")
        XCTAssertEqual(Config.load(from: url), Config.defaults)
    }

    func testLoadValidFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        var cfg = Config.defaults
        cfg.maxDots = 3
        try StateFile.encoder().encode(cfg).write(to: url)
        XCTAssertEqual(Config.load(from: url).maxDots, 3)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ConfigTests`
Expected: compile failure — unknown `RGBA`, `Config`.

- [ ] **Step 3: Implement `Config`**

`Sources/SessionDotsCore/Config.swift`:

```swift
import Foundation

public struct RGBA: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    /// Parse "#rrggbb". Invalid input falls back to opaque black.
    public static func hex(_ s: String) -> RGBA {
        var hex = s
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else {
            return RGBA(red: 0, green: 0, blue: 0)
        }
        return RGBA(
            red: Double((value >> 16) & 0xff) / 255.0,
            green: Double((value >> 8) & 0xff) / 255.0,
            blue: Double(value & 0xff) / 255.0
        )
    }

    public func dimmed(_ factor: Double = 0.4) -> RGBA {
        RGBA(red: red, green: green, blue: blue, alpha: alpha * factor)
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var workingColor: RGBA
    public var needsInputColor: RGBA
    public var dormantUnseenColor: RGBA
    public var dormantSeenColor: RGBA
    public var staleAfterSeconds: Double
    public var maxDots: Int
    public var staleSessionTTLSeconds: Double

    public static let defaults = Config(
        workingColor: RGBA.hex("#3b82f6"),
        needsInputColor: RGBA.hex("#e0b956"),
        dormantUnseenColor: RGBA.hex("#58c142"),
        dormantSeenColor: RGBA.hex("#8a8a8a"),
        staleAfterSeconds: 600,
        maxDots: 8,
        staleSessionTTLSeconds: 86_400
    )

    /// Loads config.json. Missing file or any decode error → full defaults
    /// (a partial/invalid file is NOT merged — documented limitation, YAGNI for v1).
    public static func load(from url: URL) -> Config {
        guard let data = try? Data(contentsOf: url),
              let cfg = try? StateFile.decoder().decode(Config.self, from: data) else {
            return .defaults
        }
        return cfg
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ConfigTests`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit (you run)**

```bash
git add -A
git commit -m "feat: Config + RGBA color parsing"
```

---

### Task 6: Display state + dot appearance

Compute the 4-state display (plus stale) from a record + focus overlay, and map it to a drawable appearance.

**Files:**
- Create: `Sources/SessionDotsCore/Display.swift`
- Test: `Tests/SessionDotsCoreTests/DisplayTests.swift`

**Interfaces:**
- Consumes: `SessionRecord`, `Config`, `RGBA` (Tasks 2, 5).
- Produces: `enum DisplayState { working, workingStale, needsInput, dormantUnseen, dormantSeen }`; `struct DotAppearance { color: RGBA; filled: Bool; pulse: Bool }`; `func displayState(for: SessionRecord, focusedAt: Date?, now: Date, staleAfter: TimeInterval) -> DisplayState`; `func appearance(for: DisplayState, config: Config) -> DotAppearance`.

- [ ] **Step 1: Write the failing test**

`Tests/SessionDotsCoreTests/DisplayTests.swift`:

```swift
import XCTest
@testable import SessionDotsCore

final class DisplayTests: XCTestCase {
    private func record(base: BaseState, dormantKind: DormantKind?, updatedAt: Date) -> SessionRecord {
        SessionRecord(sessionId: "s", base: base, dormantKind: dormantKind,
                      updatedAt: updatedAt, startedAt: updatedAt, cwd: "/a",
                      tty: nil, termProgram: nil, itermSessionId: nil)
    }

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testWorkingFresh() {
        let r = record(base: .working, dormantKind: nil, updatedAt: now.addingTimeInterval(-10))
        XCTAssertEqual(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600), .working)
    }

    func testWorkingStale() {
        let r = record(base: .working, dormantKind: nil, updatedAt: now.addingTimeInterval(-601))
        XCTAssertEqual(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600), .workingStale)
    }

    func testNeedsInput() {
        let r = record(base: .needsInput, dormantKind: nil, updatedAt: now)
        XCTAssertEqual(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600), .needsInput)
    }

    func testFreshDormantIsSeen() {
        let r = record(base: .dormant, dormantKind: .fresh, updatedAt: now)
        XCTAssertEqual(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600), .dormantSeen)
    }

    func testStoppedDormantUnseenWithoutFocus() {
        let r = record(base: .dormant, dormantKind: .stopped, updatedAt: now)
        XCTAssertEqual(displayState(for: r, focusedAt: nil, now: now, staleAfter: 600), .dormantUnseen)
    }

    func testStoppedDormantSeenWhenFocusedAfterStop() {
        let r = record(base: .dormant, dormantKind: .stopped, updatedAt: now)
        XCTAssertEqual(displayState(for: r, focusedAt: now.addingTimeInterval(5), now: now, staleAfter: 600), .dormantSeen)
    }

    func testStoppedDormantStillUnseenWhenFocusBeforeStop() {
        let r = record(base: .dormant, dormantKind: .stopped, updatedAt: now)
        XCTAssertEqual(displayState(for: r, focusedAt: now.addingTimeInterval(-5), now: now, staleAfter: 600), .dormantUnseen)
    }

    func testAppearanceSeenIsHollow() {
        XCTAssertFalse(appearance(for: .dormantSeen, config: .defaults).filled)
    }

    func testAppearanceWorkingPulses() {
        XCTAssertTrue(appearance(for: .working, config: .defaults).pulse)
        XCTAssertFalse(appearance(for: .workingStale, config: .defaults).pulse)
    }

    func testAppearanceNeedsInputColor() {
        XCTAssertEqual(appearance(for: .needsInput, config: .defaults).color, RGBA.hex("#e0b956"))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DisplayTests`
Expected: compile failure — unknown `DisplayState`, `DotAppearance`, `displayState`, `appearance`.

- [ ] **Step 3: Implement `Display`**

`Sources/SessionDotsCore/Display.swift`:

```swift
import Foundation

public enum DisplayState: Equatable, Sendable {
    case working
    case workingStale
    case needsInput
    case dormantUnseen
    case dormantSeen
}

public struct DotAppearance: Equatable, Sendable {
    public let color: RGBA
    public let filled: Bool
    public let pulse: Bool
}

public func displayState(
    for record: SessionRecord,
    focusedAt: Date?,
    now: Date,
    staleAfter: TimeInterval
) -> DisplayState {
    switch record.base {
    case .working:
        return now.timeIntervalSince(record.updatedAt) > staleAfter ? .workingStale : .working
    case .needsInput:
        return .needsInput
    case .dormant:
        switch record.dormantKind {
        case .fresh, .none:
            return .dormantSeen
        case .stopped:
            if let focusedAt, focusedAt >= record.updatedAt { return .dormantSeen }
            return .dormantUnseen
        }
    }
}

public func appearance(for state: DisplayState, config: Config) -> DotAppearance {
    switch state {
    case .working:
        return DotAppearance(color: config.workingColor, filled: true, pulse: true)
    case .workingStale:
        return DotAppearance(color: config.workingColor.dimmed(), filled: true, pulse: false)
    case .needsInput:
        return DotAppearance(color: config.needsInputColor, filled: true, pulse: false)
    case .dormantUnseen:
        return DotAppearance(color: config.dormantUnseenColor, filled: true, pulse: false)
    case .dormantSeen:
        return DotAppearance(color: config.dormantSeenColor, filled: false, pulse: false)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DisplayTests`
Expected: PASS (10 tests).

- [ ] **Step 5: Commit (you run)**

```bash
git add -A
git commit -m "feat: display state + dot appearance mapping"
```

---

### Task 7: Sessions projector

The pure heart of the store: turn raw records + focus overlay into a sorted, pruned, display-tagged list.

**Files:**
- Create: `Sources/SessionDotsCore/Projector.swift`
- Test: `Tests/SessionDotsCoreTests/ProjectorTests.swift`

**Interfaces:**
- Consumes: `SessionRecord`, `Config`, `DisplayState`, `displayState()` (Tasks 2, 5, 6).
- Produces: `struct SessionView: Equatable { record: SessionRecord; display: DisplayState }`; `func projectSessions(records: [SessionRecord], focusedAt: [String: Date], now: Date, config: Config) -> [SessionView]` (sorted by `startedAt` ascending; stopped-dormant records older than `staleSessionTTLSeconds` pruned).

- [ ] **Step 1: Write the failing test**

`Tests/SessionDotsCoreTests/ProjectorTests.swift`:

```swift
import XCTest
@testable import SessionDotsCore

final class ProjectorTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func rec(_ id: String, base: BaseState, dormantKind: DormantKind? = nil,
                     started: TimeInterval, updated: TimeInterval) -> SessionRecord {
        SessionRecord(sessionId: id, base: base, dormantKind: dormantKind,
                      updatedAt: now.addingTimeInterval(updated),
                      startedAt: now.addingTimeInterval(started),
                      cwd: "/a", tty: nil, termProgram: nil, itermSessionId: nil)
    }

    func testSortsByStartedAtAscending() {
        let records = [
            rec("late", base: .working, started: -10, updated: -1),
            rec("early", base: .working, started: -100, updated: -1),
        ]
        let views = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        XCTAssertEqual(views.map { $0.record.sessionId }, ["early", "late"])
    }

    func testPrunesOldStoppedDormant() {
        let records = [
            rec("old", base: .dormant, dormantKind: .stopped, started: -100_000, updated: -90_000),
            rec("recent", base: .dormant, dormantKind: .stopped, started: -100, updated: -50),
        ]
        let views = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        XCTAssertEqual(views.map { $0.record.sessionId }, ["recent"])
    }

    func testKeepsOldFreshDormant() {
        // fresh dormant (just opened, never stopped) is never pruned by the stopped-TTL rule
        let records = [rec("fresh", base: .dormant, dormantKind: .fresh, started: -100_000, updated: -90_000)]
        let views = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        XCTAssertEqual(views.count, 1)
    }

    func testAppliesFocusOverlay() {
        let records = [rec("s", base: .dormant, dormantKind: .stopped, started: -100, updated: -50)]
        let unseen = projectSessions(records: records, focusedAt: [:], now: now, config: .defaults)
        XCTAssertEqual(unseen.first?.display, .dormantUnseen)
        let seen = projectSessions(records: records, focusedAt: ["s": now.addingTimeInterval(-40)], now: now, config: .defaults)
        XCTAssertEqual(seen.first?.display, .dormantSeen)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ProjectorTests`
Expected: compile failure — unknown `SessionView`, `projectSessions`.

- [ ] **Step 3: Implement `Projector`**

`Sources/SessionDotsCore/Projector.swift`:

```swift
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
            // Prune crashed/abandoned sessions: only stopped-dormant records that
            // haven't updated within the TTL (fresh dormant / working / needsInput are kept).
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
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ProjectorTests`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit (you run)**

```bash
git add -A
git commit -m "feat: sessions projector (sort + prune + focus overlay)"
```

---

### Task 8: SeenResolver

Pure matching from a frontmost-window snapshot to a session id.

**Files:**
- Create: `Sources/SessionDotsCore/SeenResolver.swift`
- Test: `Tests/SessionDotsCoreTests/SeenResolverTests.swift`

**Interfaces:**
- Consumes: `SessionRecord` (Task 2).
- Produces: `struct FrontmostInfo: Equatable { bundleId: String; tty: String?; windowTitle: String? }`; `func resolveSeenSession(frontmost: FrontmostInfo, sessions: [SessionRecord]) -> String?` (tty exact match wins; else window-title contains cwd or its last path component, preferring the most recently updated; else nil).

- [ ] **Step 1: Write the failing test**

`Tests/SessionDotsCoreTests/SeenResolverTests.swift`:

```swift
import XCTest
@testable import SessionDotsCore

final class SeenResolverTests: XCTestCase {
    private func rec(_ id: String, cwd: String, tty: String?, updated: TimeInterval) -> SessionRecord {
        SessionRecord(sessionId: id, base: .dormant, dormantKind: .stopped,
                      updatedAt: Date(timeIntervalSince1970: 1_700_000_000 + updated),
                      startedAt: Date(timeIntervalSince1970: 1_700_000_000),
                      cwd: cwd, tty: tty, termProgram: nil, itermSessionId: nil)
    }

    func testTtyMatchWins() {
        let sessions = [
            rec("a", cwd: "/x/alpha", tty: "/dev/ttys001", updated: 0),
            rec("b", cwd: "/x/beta", tty: "/dev/ttys002", updated: 0),
        ]
        let front = FrontmostInfo(bundleId: "com.apple.Terminal", tty: "/dev/ttys002", windowTitle: nil)
        XCTAssertEqual(resolveSeenSession(frontmost: front, sessions: sessions), "b")
    }

    func testTitleBasenameMatch() {
        let sessions = [rec("a", cwd: "/Users/me/myproj", tty: nil, updated: 0)]
        let front = FrontmostInfo(bundleId: "dev.warp.Warp-Stable", tty: nil, windowTitle: "myproj — claude")
        XCTAssertEqual(resolveSeenSession(frontmost: front, sessions: sessions), "a")
    }

    func testTitleAmbiguityPrefersMostRecent() {
        let sessions = [
            rec("old", cwd: "/Users/me/myproj", tty: nil, updated: 0),
            rec("new", cwd: "/Users/me/myproj", tty: nil, updated: 100),
        ]
        let front = FrontmostInfo(bundleId: "dev.warp.Warp-Stable", tty: nil, windowTitle: "myproj")
        XCTAssertEqual(resolveSeenSession(frontmost: front, sessions: sessions), "new")
    }

    func testNoMatchReturnsNil() {
        let sessions = [rec("a", cwd: "/x/alpha", tty: "/dev/ttys001", updated: 0)]
        let front = FrontmostInfo(bundleId: "com.apple.Terminal", tty: "/dev/ttys999", windowTitle: "")
        XCTAssertNil(resolveSeenSession(frontmost: front, sessions: sessions))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter SeenResolverTests`
Expected: compile failure — unknown `FrontmostInfo`, `resolveSeenSession`.

- [ ] **Step 3: Implement `SeenResolver`**

`Sources/SessionDotsCore/SeenResolver.swift`:

```swift
import Foundation

public struct FrontmostInfo: Equatable, Sendable {
    public let bundleId: String
    public let tty: String?
    public let windowTitle: String?

    public init(bundleId: String, tty: String?, windowTitle: String?) {
        self.bundleId = bundleId
        self.tty = tty
        self.windowTitle = windowTitle
    }
}

public func resolveSeenSession(frontmost: FrontmostInfo, sessions: [SessionRecord]) -> String? {
    // 1. Exact tty match (reliable; Apple Terminal / iTerm2 via AppleScript).
    if let tty = frontmost.tty, !tty.isEmpty,
       let match = sessions.first(where: { $0.tty == tty }) {
        return match.sessionId
    }
    // 2. Window-title contains the cwd or its last path component (best-effort).
    if let title = frontmost.windowTitle, !title.isEmpty {
        let candidates = sessions.filter { rec in
            title.contains(rec.cwd) || title.contains((rec.cwd as NSString).lastPathComponent)
        }
        return candidates.max(by: { $0.updatedAt < $1.updatedAt })?.sessionId
    }
    return nil
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter SeenResolverTests`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit (you run)**

```bash
git add -A
git commit -m "feat: SeenResolver frontmost-window -> session matching"
```

---

### Task 9: GUI — status item, dot rendering, popover, app bootstrap

The menu-bar UI. Verified manually (AppKit/SwiftUI). This task makes a real running app possible (replaces the Task 4 `AppMain` stub).

**Files:**
- Modify: `Sources/SessionDots/AppMain.swift` (replace stub)
- Create: `Sources/SessionDots/StateStore.swift`
- Create: `Sources/SessionDots/StatusItemController.swift`
- Create: `Sources/SessionDots/SessionListView.swift`

**Interfaces:**
- Consumes: `Config`, `projectSessions`, `SessionView`, `appearance`, `StateFile` (Core).
- Produces: `final class StateStore` (`init(stateDir:config:)`, `var onChange: (([SessionView]) -> Void)?`, `func start()`, `func markSeen(_ id: String)`, `func currentRecords() -> [SessionRecord]`); `final class StatusItemController` (`init(config:)`, `func update(_ views: [SessionView])`, `var onMarkSeen: ((String) -> Void)?`); `enum AppMain { static func main() }`.

- [ ] **Step 1: Implement `StateStore` (1s polling)**

`Sources/SessionDots/StateStore.swift`:

```swift
import Foundation
import SessionDotsCore

final class StateStore {
    private let stateDir: URL
    private let config: Config
    private var focusedAt: [String: Date] = [:]
    private var timer: Timer?

    var onChange: (([SessionView]) -> Void)?

    init(stateDir: URL, config: Config) {
        self.stateDir = stateDir
        self.config = config
    }

    func start() {
        try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        // Poll once per second: cheap (dir is tiny) and also re-derives stale/pruned state
        // without needing a file change. (FSEvents is a possible future optimization.)
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    func markSeen(_ id: String) {
        focusedAt[id] = Date()
        refresh()
    }

    func currentRecords() -> [SessionRecord] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: stateDir, includingPropertiesForKeys: nil) else { return [] }
        return urls.filter { $0.pathExtension == "json" }.compactMap { try? StateFile.read($0) }
    }

    private func refresh() {
        let views = projectSessions(
            records: currentRecords(),
            focusedAt: focusedAt,
            now: Date(),
            config: config
        )
        onChange?(views)
    }
}
```

- [ ] **Step 2: Implement `StatusItemController` + dot rendering**

`Sources/SessionDots/StatusItemController.swift`:

```swift
import AppKit
import SwiftUI
import SessionDotsCore

final class StatusItemController {
    private let item: NSStatusItem
    private let config: Config
    private let popover = NSPopover()
    private var views: [SessionView] = []
    private var pulsePhase: CGFloat = 0
    private var pulseTimer: Timer?

    var onMarkSeen: ((String) -> Void)?

    init(config: Config) {
        self.config = config
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        popover.behavior = .transient

        // Animate pulse for working dots.
        let t = Timer(timeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.pulsePhase += 0.06
            if self.views.contains(where: { appearance(for: $0.display, config: self.config).pulse }) {
                self.render()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        pulseTimer = t
        render()
    }

    func update(_ views: [SessionView]) {
        self.views = views
        render()
        if popover.isShown { updatePopoverContent() }
    }

    private func render() {
        let dotDiameter: CGFloat = 8
        let spacing: CGFloat = 5
        let sidePadding: CGFloat = 4
        let height = NSStatusBar.system.thickness

        let shown = Array(views.prefix(config.maxDots))
        let overflow = views.count - shown.count
        let overflowWidth: CGFloat = overflow > 0 ? 16 : 0

        let count = CGFloat(shown.count)
        let width = max(dotDiameter,
                        sidePadding * 2 + count * dotDiameter + max(0, count - 1) * spacing + overflowWidth)

        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        var x = sidePadding
        let y = (height - dotDiameter) / 2
        for view in shown {
            let look = appearance(for: view.display, config: config)
            var color = look.color
            if look.pulse {
                // oscillate alpha between ~0.45 and 1.0
                let osc: Double = 0.725 + 0.275 * cos(Double(pulsePhase))
                color = RGBA(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha * osc)
            }
            let ns = NSColor(red: CGFloat(color.red), green: CGFloat(color.green),
                             blue: CGFloat(color.blue), alpha: CGFloat(color.alpha))
            let rect = NSRect(x: x, y: y, width: dotDiameter, height: dotDiameter)
            let path = NSBezierPath(ovalIn: look.filled ? rect : rect.insetBy(dx: 0.75, dy: 0.75))
            if look.filled {
                ns.setFill(); path.fill()
            } else {
                ns.setStroke(); path.lineWidth = 1.5; path.stroke()
            }
            x += dotDiameter + spacing
        }
        if overflow > 0 {
            let text = "+\(overflow)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
            text.draw(at: NSPoint(x: x, y: y - 1), withAttributes: attrs)
        }
        image.unlockFocus()
        image.isTemplate = false
        item.button?.image = image
        item.length = width
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item.button {
            updatePopoverContent()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func updatePopoverContent() {
        let root = SessionListView(views: views, config: config) { [weak self] id in
            self?.onMarkSeen?(id)
        }
        popover.contentViewController = NSHostingController(rootView: root)
    }
}
```

- [ ] **Step 3: Implement the SwiftUI popover**

`Sources/SessionDots/SessionListView.swift`:

```swift
import SwiftUI
import SessionDotsCore

struct SessionListView: View {
    let views: [SessionView]
    let config: Config
    let onTap: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if views.isEmpty {
                Text("No active Claude Code sessions")
                    .foregroundStyle(.secondary)
                    .padding(12)
            } else {
                ForEach(views, id: \.record.sessionId) { view in
                    Button {
                        onTap(view.record.sessionId)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(swiftColor(view.display))
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 1) {
                                Text((view.record.cwd as NSString).lastPathComponent)
                                    .font(.system(size: 12, weight: .medium))
                                Text(label(view.display))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: 260)
        .padding(.vertical, 4)
    }

    private func label(_ s: DisplayState) -> String {
        switch s {
        case .working:       return "Working"
        case .workingStale:  return "Working (stale)"
        case .needsInput:    return "Needs input"
        case .dormantUnseen: return "Done — unseen"
        case .dormantSeen:   return "Done"
        }
    }

    private func swiftColor(_ s: DisplayState) -> Color {
        let a = appearance(for: s, config: config)
        return Color(red: a.color.red, green: a.color.green, blue: a.color.blue)
            .opacity(a.filled ? a.color.alpha : 0.5)
    }
}
```

- [ ] **Step 4: Implement the real `AppMain` (replace the Task 4 stub)**

`Sources/SessionDots/AppMain.swift`:

```swift
import AppKit
import SessionDotsCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusItemController!
    private var store: StateStore!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let config = Config.load(from: home.appendingPathComponent(".claude/session-dots/config.json"))
        let stateDir = home.appendingPathComponent(".claude/session-dots/state", isDirectory: true)

        controller = StatusItemController(config: config)
        store = StateStore(stateDir: stateDir, config: config)

        store.onChange = { [weak self] views in self?.controller.update(views) }
        controller.onMarkSeen = { [weak self] id in self?.store.markSeen(id) }
        store.start()
        // FocusMonitor is wired in Task 10.
    }
}

enum AppMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory) // no Dock icon (matches LSUIElement)
        let delegate = AppDelegate()
        app.delegate = delegate
        // Retain the delegate for the process lifetime.
        objc_setAssociatedObject(app, "sessiondots.delegate", delegate, .OBJC_ASSOCIATION_RETAIN)
        app.run()
    }
}
```

- [ ] **Step 5: Build and verify the menu-bar dots render**

Run:

```bash
swift build
# seed two fake sessions
mkdir -p ~/.claude/session-dots/state
printf '{"sessionId":"s1","base":"working","updatedAt":"2099-01-01T00:00:00Z","startedAt":"2099-01-01T00:00:00Z","cwd":"/tmp/alpha"}' > ~/.claude/session-dots/state/s1.json
printf '{"sessionId":"s2","base":"dormant","dormantKind":"stopped","updatedAt":"2099-01-01T00:00:00Z","startedAt":"2099-01-01T00:00:01Z","cwd":"/tmp/beta"}' > ~/.claude/session-dots/state/s2.json
.build/debug/SessionDots run
```

Expected: a pulsing blue dot (s1) and a solid green dot (s2) appear in the menu bar, left of the system icons. Clicking opens a popover listing "alpha — Working" and "beta — Done — unseen". `Ctrl-C` in the terminal to quit. Then clean up: `rm ~/.claude/session-dots/state/s1.json ~/.claude/session-dots/state/s2.json`.

- [ ] **Step 6: Commit (you run)**

```bash
git add -A
git commit -m "feat: menu-bar status item, dot rendering, popover, app bootstrap"
```

---

### Task 10: FocusMonitor + TerminalProbes

Detect the frontmost terminal window and mark the matching session seen. Verified manually (needs Accessibility/Automation permissions).

**Files:**
- Create: `Sources/SessionDots/TerminalProbes.swift`
- Create: `Sources/SessionDots/FocusMonitor.swift`
- Modify: `Sources/SessionDots/AppMain.swift` (wire the monitor into `AppDelegate`)

**Interfaces:**
- Consumes: `FrontmostInfo`, `resolveSeenSession`, `SessionRecord` (Core); `StateStore.currentRecords()` / `markSeen` (Task 9).
- Produces: `protocol FrontmostProbe { func current() -> FrontmostInfo? }`; `final class SystemFrontmostProbe: FrontmostProbe`; `final class FocusMonitor` (`init(probe:sessionsProvider:)`, `var onSeen: ((String) -> Void)?`, `func start()`).

- [ ] **Step 1: Implement `TerminalProbes`**

`Sources/SessionDots/TerminalProbes.swift`:

```swift
import AppKit
import ApplicationServices
import SessionDotsCore

protocol FrontmostProbe {
    func current() -> FrontmostInfo?
}

final class SystemFrontmostProbe: FrontmostProbe {
    // Terminal hosts we attempt to map. Others are ignored (no false matches).
    private let terminalBundleIds: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "com.microsoft.VSCode",
    ]

    func current() -> FrontmostInfo? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleId = app.bundleIdentifier,
              terminalBundleIds.contains(bundleId) else { return nil }
        return FrontmostInfo(
            bundleId: bundleId,
            tty: tty(for: bundleId),
            windowTitle: focusedWindowTitle(pid: app.processIdentifier)
        )
    }

    /// tty of the focused tab — reliable only for Terminal and iTerm2 (AppleScript).
    private func tty(for bundleId: String) -> String? {
        let script: String?
        switch bundleId {
        case "com.apple.Terminal":
            script = "tell application \"Terminal\" to return tty of selected tab of front window"
        case "com.googlecode.iterm2":
            script = "tell application \"iTerm2\" to return tty of current session of current window"
        default:
            script = nil
        }
        guard let source = script, let apple = NSAppleScript(source: source) else { return nil }
        var err: NSDictionary?
        let result = apple.executeAndReturnError(&err)
        if err != nil { return nil }
        let value = result.stringValue
        return (value?.isEmpty == false) ? value : nil
    }

    /// Focused window title via the Accessibility API (requires Accessibility permission).
    private func focusedWindowTitle(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let windowEl = window else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowEl as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success
        else { return nil }
        return title as? String
    }
}
```

- [ ] **Step 2: Implement `FocusMonitor`**

`Sources/SessionDots/FocusMonitor.swift`:

```swift
import AppKit
import SessionDotsCore

final class FocusMonitor {
    private let probe: FrontmostProbe
    private let sessionsProvider: () -> [SessionRecord]
    var onSeen: ((String) -> Void)?

    init(probe: FrontmostProbe, sessionsProvider: @escaping () -> [SessionRecord]) {
        self.probe = probe
        self.sessionsProvider = sessionsProvider
    }

    func start() {
        // Prompt for Accessibility permission once (needed for window-title probing).
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appActivated),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    @objc private func appActivated() {
        guard let info = probe.current() else { return }
        if let id = resolveSeenSession(frontmost: info, sessions: sessionsProvider()) {
            onSeen?(id)
        }
    }
}
```

- [ ] **Step 3: Wire `FocusMonitor` into `AppDelegate`**

In `Sources/SessionDots/AppMain.swift`, add a stored property and wiring inside `applicationDidFinishLaunching` (after `store.start()`):

```swift
    private var focusMonitor: FocusMonitor!
```

```swift
        focusMonitor = FocusMonitor(
            probe: SystemFrontmostProbe(),
            sessionsProvider: { [weak store] in store?.currentRecords() ?? [] }
        )
        focusMonitor.onSeen = { [weak self] id in self?.store.markSeen(id) }
        focusMonitor.start()
```

- [ ] **Step 4: Build and verify focus marks a session seen**

Run:

```bash
swift build
mkdir -p ~/.claude/session-dots/state
# a stopped/unseen session whose cwd basename matches a Terminal window title
printf '{"sessionId":"focus-test","base":"dormant","dormantKind":"stopped","updatedAt":"2099-01-01T00:00:00Z","startedAt":"2099-01-01T00:00:00Z","cwd":"%s"}' "$HOME" > ~/.claude/session-dots/state/focus-test.json
.build/debug/SessionDots run
```

Then: grant Accessibility permission when prompted (System Settings → Privacy & Security → Accessibility). Open a Terminal/iTerm window whose title contains your home folder name (or `cd ~`), and click it to focus. The dot should flip from solid green (unseen) to a hollow gray ring (seen), and the popover row should change from "Done — unseen" to "Done". Clean up: `rm ~/.claude/session-dots/state/focus-test.json`.

> Note: For Warp/VS Code, title-matching is best-effort; if it doesn't resolve, clicking the row in the popover still marks it seen (Task 9 wiring).

- [ ] **Step 5: Commit (you run)**

```bash
git add -A
git commit -m "feat: focus detection marks dormant sessions seen"
```

---

### Task 11: Plugin packaging + build script + end-to-end install

Bundle everything as a Claude Code plugin and verify the full loop with a real session.

**Files:**
- Create: `Resources/Info.plist`
- Create: `scripts/build-app.sh`
- Create: `plugin/.claude-plugin/plugin.json`
- Create: `plugin/hooks/hooks.json`

**Interfaces:**
- Consumes: the built `SessionDots` executable; bundle id `io.prefect.sessiondots`.
- Produces: `plugin/bin/SessionDots.app` (built artifact); a working `--plugin-dir` install.

- [ ] **Step 1: Create `Resources/Info.plist`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>SessionDots</string>
    <key>CFBundleDisplayName</key>
    <string>SessionDots</string>
    <key>CFBundleIdentifier</key>
    <string>io.prefect.sessiondots</string>
    <key>CFBundleExecutable</key>
    <string>SessionDots</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>SessionDots reads the focused terminal tab to mark a Claude Code session as seen.</string>
</dict>
</plist>
```

- [ ] **Step 2: Create `scripts/build-app.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
swift build -c release --package-path "$ROOT"

BIN="$ROOT/.build/release/SessionDots"
APP="$ROOT/plugin/bin/SessionDots.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/SessionDots"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# Ad-hoc sign so macOS gives the bundle a stable TCC identity.
codesign --force --deep --sign - "$APP" 2>/dev/null || true

echo "Built $APP"
```

Make it executable:

```bash
chmod +x /Users/nicholas/projects/personal/ai-desktop-notifications/scripts/build-app.sh
```

- [ ] **Step 3: Create `plugin/.claude-plugin/plugin.json`**

```json
{
  "name": "session-dots",
  "description": "Menu-bar status dots for Claude Code sessions (working / needs-input / dormant).",
  "version": "0.1.0"
}
```

> NOTE: do NOT add a `"hooks": "./hooks/hooks.json"` key — Claude Code auto-loads the
> standard `hooks/hooks.json`, and referencing it again causes a "Duplicate hooks file"
> load error. The manifest's `hooks` field is only for *additional* hook files.

- [ ] **Step 4: Create `plugin/hooks/hooks.json`**

Every event invokes the bundled binary's `emit` subcommand (exec form, so the path with spaces needs no quoting). `emit` reads the hook JSON from stdin and branches internally — no matchers needed.

```json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [ { "type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots", "args": ["emit"] } ] }
    ],
    "UserPromptSubmit": [
      { "hooks": [ { "type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots", "args": ["emit"] } ] }
    ],
    "PreToolUse": [
      { "hooks": [ { "type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots", "args": ["emit"] } ] }
    ],
    "PostToolUse": [
      { "hooks": [ { "type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots", "args": ["emit"] } ] }
    ],
    "Notification": [
      { "hooks": [ { "type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots", "args": ["emit"] } ] }
    ],
    "Stop": [
      { "hooks": [ { "type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots", "args": ["emit"] } ] }
    ],
    "SessionEnd": [
      { "hooks": [ { "type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots", "args": ["emit"] } ] }
    ]
  }
}
```

- [ ] **Step 5: Build the app bundle**

Run:

```bash
/Users/nicholas/projects/personal/ai-desktop-notifications/scripts/build-app.sh
ls /Users/nicholas/projects/personal/ai-desktop-notifications/plugin/bin/SessionDots.app/Contents/MacOS/SessionDots
```

Expected: prints `Built .../plugin/bin/SessionDots.app` and the executable path exists.

- [ ] **Step 6: End-to-end verify with a real Claude Code session**

Run (in a separate terminal):

```bash
cd /Users/nicholas/projects/personal/ai-desktop-notifications
claude --plugin-dir ./plugin
```

Then, inside that Claude session, verify the lifecycle in the menu bar:
1. On launch → a dot appears (dormant-seen / gray-ish — the app auto-launched by the `SessionStart` hook).
2. Submit a prompt that runs a tool → dot turns blue and pulses (working).
3. Trigger a permission prompt (e.g. a command needing approval) → dot turns amber (needs-input).
4. Let it finish → dot turns solid green (dormant-unseen).
5. Focus a different window then refocus the Claude terminal → dot becomes a hollow gray ring (dormant-seen).
6. Exit the session (`/exit`) → dot disappears (SessionEnd removed the file).

Expected: all six transitions observed. Your existing `wsh badge` hooks continue to fire alongside, unchanged.

- [ ] **Step 7: Commit (you run)**

```bash
git add -A
git commit -m "feat: package as Claude Code plugin (hooks + bundled app) + build script"
```

---

## Permanent Install (post-implementation, optional)

For everyday use beyond `--plugin-dir`, set up a local marketplace once:

```bash
# create a marketplace pointing at the plugin, then:
/plugin marketplace add /Users/nicholas/projects/personal/ai-desktop-notifications
/plugin install session-dots
```

After any rebuild (`scripts/build-app.sh`) and plugin update, macOS may re-prompt for Accessibility/Automation permission because the cache path changes — this is the accepted trade-off of running from the plugin cache.

---

## Notes & Accepted Limitations

- **Polling vs FSEvents:** the store polls the state dir every 1s (simpler than FSEvents; the directory is tiny). FSEvents is a possible future optimization.
- **Warp/VS Code focus mapping** is best-effort (window-title ↔ cwd); the popover row-click fallback covers misses.
- **Partial config.json** is not merged — any decode error falls back to full defaults.
- **A long single tool call** with no intermediate hook events renders `working`→stale (dimmed) after `staleAfterSeconds`; tune via config.
- **TCC re-prompt** after plugin updates (running from cache path, as designed).
