# SessionDots — Design

**Date:** 2026-06-25
**Status:** Approved for planning

## Summary

A native macOS menu-bar app that shows a colored dot for each active Claude Code
session, indicating whether the session is working, needs input, or is dormant
(with dormant further split into *unseen* and *seen*). It is distributed as a
Claude Code **plugin** that bundles both the hooks (which emit session state) and
the compiled app binary (which renders the dots).

## Goals

- One menu-bar dot per active Claude Code session, color-coded by state.
- Works for Claude Code running in any host (Warp, Terminal, iTerm2, VS Code,
  Claude Code desktop app) — they all share the same hooks + `~/.claude` files.
- Distinguish four states: **working**, **needs-input**, **dormant-unseen**,
  **dormant-seen**.
- Dots sit in the third-party region of the menu bar (always left of system items
  like volume/battery/Control Center — this is automatic for `NSStatusItem`).
- Packaged as a self-contained Claude Code plugin (hooks + bundled app).

## Non-goals

- Tracking Claude *desktop chat app* conversations (no hook system there).
- Cross-platform support (macOS only).
- Forcing the dots to be the leftmost third-party item (macOS provides no API to
  guarantee ordering among third-party status items; users can ⌘-drag).

## State Model

Four states per session. All transitions are driven by hooks **except** the
`seen` distinction, which the GUI derives from terminal focus.

| State | Meaning | Default style |
|-------|---------|---------------|
| `working` | Claude is actively processing | blue, gentle pulse |
| `needsInput` | waiting on the user (permission / elicitation / AskUserQuestion / idle) | amber `#e0b956` |
| `dormantUnseen` | finished, user has not looked yet | green `#58c142`, solid |
| `dormantSeen` | finished, user has viewed its terminal | gray, dim hollow ring |

**Stale (display-only):** a `working` session with no event for a configurable
TTL (default 10 minutes — a single long tool call emits no intermediate events)
renders dimmed. This is a derived rendering treatment, not a stored state.

Colors and TTLs are configurable via `~/.claude/session-dots/config.json`.

## Reducer (Event → State)

The core is a pure function `reduce(current, event) -> newState`, trivially
unit-testable.

- `SessionStart` → register session; record `cwd`, `tty`, `TERM_PROGRAM`,
  `ITERM_SESSION_ID`; state `dormantSeen` (the user is right there).
- `UserPromptSubmit`, `PostToolUse` → `working` (refresh heartbeat timestamp).
- `PreToolUse` → `emit` inspects `tool_name`: `AskUserQuestion` ⇒ `needsInput`,
  any other tool ⇒ `working`. A single `PreToolUse` hook (no matcher) handles
  both, so there is never more than one `emit` per `PreToolUse` event (no
  state-file race).
- `Notification[permission_prompt | elicitation_dialog | idle_prompt]` →
  `needsInput`.
- `Stop` → `dormantUnseen`.
- `SessionEnd` → remove session (dot disappears).
- **Focus detected on the session's terminal** (GUI-side, not a hook):
  `dormantUnseen → dormantSeen`.

`seen` is GUI-internal state (not persisted; after an app restart, dormant
sessions show as *unseen* — acceptable). Hooks and the GUI therefore never write
the same data, so there are no file-write races.

## Ordering

Dots are ordered by **session start time** (stable). A dot keeps its slot for the
life of the session regardless of state changes — dots never reshuffle. Capped at
8 visible dots with a `+N` overflow indicator (overflow chooses the most recently
started beyond the cap; documented, not silent).

## Architecture

A single Swift Package Manager executable, shipped inside a `SessionDots.app`
bundle, operating in two modes selected by argv:

### `SessionDots emit` (hook entrypoint)
- Reads the hook's stdin JSON (`session_id`, `cwd`, `transcript_path`,
  `hook_event_name`, event-specific fields) plus inherited env vars
  (`TERM_PROGRAM`, `ITERM_SESSION_ID`, tty).
- Writes/updates `~/.claude/session-dots/state/<session_id>.json` atomically
  (temp file + rename).
- Launches the GUI (`SessionDots run`) if it is not already running.
- **Always exits 0** and never emits to stdout — a hook must never break or slow
  the session. Unparseable input is a silent no-op.
- Implemented in Swift (no `jq` / bash JSON-parsing dependency).

### `SessionDots run` (menu-bar GUI)
- `LSUIElement` app (no Dock icon).
- Runs **directly from the plugin cache** via `${CLAUDE_PLUGIN_ROOT}`. No
  self-installation. A one-time macOS permission re-prompt after a plugin update
  (because the cache path changes) is accepted.

### Components
- **Reducer** (`Core/SessionState.swift`) — pure state machine.
- **StateFile** (`Core/StateFile.swift`) — atomic read/write of per-session JSON
  (hook-written facts only: state, timestamp, cwd, tty, term_program,
  iterm_session_id).
- **StateStore** (`Store/StateStore.swift`) — FSEvents watcher on the state dir →
  in-memory `[Session]`; prunes stale/ended sessions; publishes changes. Scans
  existing files on launch.
- **StatusItemController + DotsView** (`UI/`) — one `NSStatusItem` hosting a
  custom-drawn `NSView` row of dots, ordered by start time, capped with `+N`.
  Click opens the popover.
- **SessionListView** (`UI/`, SwiftUI popover) — per session: dot, cwd basename,
  state label, time-in-state, terminal app. Clicking a row marks it seen and
  (bonus) can focus that terminal — a manual fallback for when auto-focus cannot
  resolve a match.
- **FocusMonitor + SeenResolver** (`Focus/`) — observes
  `NSWorkspace.didActivateApplicationNotification`; resolves the frontmost
  terminal window to a session:
  - **Apple Terminal / iTerm2:** tty match via AppleScript (reliable).
  - **Warp / VS Code / others:** window-title ↔ cwd match via the Accessibility
    (AX) API (best-effort).
  The OS probes sit behind a protocol so `SeenResolver` matching logic is testable
  without the OS. Requires Accessibility + Automation permissions (prompted once);
  degrades silently if denied.
- **Config** (`Config/Config.swift`) — colors, TTLs, dot cap from
  `~/.claude/session-dots/config.json`.

## Data Flow

```
hook fires → `SessionDots emit` → writes state file (+ launches GUI if needed)
          → FSEvents → StateStore → StatusItem redraws dots

NSWorkspace activation → FocusMonitor → SeenResolver → marks session seen → redraw
```

## Error Handling

- `emit` always exits 0; unparseable stdin → silent no-op.
- Atomic file writes (temp + rename); GUI scans existing state files on launch.
- `SessionEnd` may not fire on force-kill → StateStore prunes dormant sessions
  past a TTL and/or validates the recorded tty still has a live process; a manual
  "Clear" action is available in the popover.
- Focus permission denied → `dormantUnseen` simply never auto-flips to `seen`; the
  popover row-click fallback still works.
- A resumed session (`SessionStart` source `resume`) reuses the same
  `session_id` — no special handling needed.

## Packaging — the Plugin

```
plugin/
  .claude-plugin/
    plugin.json            # name: session-dots
  hooks/
    hooks.json             # events → ${CLAUDE_PLUGIN_ROOT}/bin/SessionDots.app/Contents/MacOS/SessionDots emit
  bin/
    SessionDots.app        # built bundle (Info.plist: LSUIElement, stable bundle id)
```

Hooks wired in `hooks.json`: `SessionStart`, `UserPromptSubmit`, `PreToolUse`
(single hook, no matcher — `emit` branches on `tool_name`), `PostToolUse`,
`Notification` (`permission_prompt` / `elicitation_dialog` / `idle_prompt`),
`Stop`, `SessionEnd`. Each invokes the bundled binary's `emit` subcommand via
`${CLAUDE_PLUGIN_ROOT}`.

The user's existing `wsh badge` hooks in `~/.claude/settings.json` remain
untouched and run alongside these.

### Repo Layout

```
ai-desktop-notifications/
  Package.swift                     # SwiftPM executable target "SessionDots"
  Sources/SessionDots/
    main.swift                      # argv dispatch: emit vs run
    Emit/EmitCommand.swift
    Core/SessionState.swift         # state enum + pure reducer
    Core/StateFile.swift            # atomic read/write
    Store/StateStore.swift          # FSEvents watcher + pruning
    UI/StatusItemController.swift
    UI/DotsView.swift               # custom NSView dot drawing
    UI/SessionListView.swift        # SwiftUI popover
    UI/DotStyle.swift               # pure state -> color/style
    Focus/FocusMonitor.swift
    Focus/SeenResolver.swift        # testable matching logic
    Focus/TerminalProbes.swift      # AppleScript/AX probes behind a protocol
    Config/Config.swift
  Tests/SessionDotsTests/
    ReducerTests.swift
    StateFileTests.swift
    StateStoreTests.swift
    SeenResolverTests.swift
    DotStyleTests.swift
  plugin/
    .claude-plugin/plugin.json
    hooks/hooks.json
    bin/                            # populated by build script
  scripts/
    build-app.sh                    # swift build -c release + assemble .app + copy to plugin/bin
  docs/superpowers/specs/
    2026-06-25-session-dots-design.md
```

### Build & Install

- `scripts/build-app.sh`: `swift build -c release`, assemble
  `SessionDots.app/Contents/{MacOS/SessionDots, Info.plist}` with
  `LSUIElement=true` and a stable bundle id, copy into `plugin/bin/`.
- Dev install: `claude --plugin-dir ./plugin`.
- Permanent: local marketplace (`/plugin marketplace add <path>` →
  `/plugin install session-dots@<marketplace>`).
- Signing: ad-hoc/unsigned is fine; the user grants Accessibility + Automation
  permissions manually in System Settings on first focus-detection use.

## Testing Strategy

TDD the pure logic:
- **Reducer** — all transitions and edge cases (e.g. `Stop` then `UserPromptSubmit`,
  `needsInput` then `Stop`, resume).
- **StateFile** — round-trip + atomic write behavior.
- **StateStore** — FSEvents-driven model updates and stale/ended pruning.
- **SeenResolver** — matching logic for tty and title↔cwd, with mocked probes.
- **DotStyle** — `state → color/style` mapping including the stale treatment.

The real focus/AppleScript/AX layer and dot rendering are verified manually with
live sessions across Warp, Terminal, and iTerm2.

## Open Risks

- **Warp / VS Code focus mapping** is best-effort (title↔cwd); the row-click
  fallback covers cases it can't resolve.
- **TCC permission re-prompt** after each plugin update (accepted trade-off of
  running from the cache path).
- A very long single tool call with no intermediate events will render as
  `working`→stale (dimmed) after the TTL even though work continues; the TTL is
  configurable to tune this.
