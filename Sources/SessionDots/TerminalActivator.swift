import AppKit
import SessionDotsCore

/// Brings a session's terminal to the front when its row is clicked in the popover.
///
/// For Apple Terminal and iTerm2 we can select the exact tab/session by its tty via
/// AppleScript (precise window focus). For everything else (Wave, Warp, VS Code, …) we
/// fall back to activating the application — the most that is reliably scriptable there.
/// Every step is best-effort and degrades silently; focusing must never throw or crash.
@MainActor
final class TerminalActivator {
    func activate(_ record: SessionRecord) {
        let bundleId = Self.bundleId(forTermProgram: record.termProgram)

        // Precise tab/session selection where the terminal supports it.
        if let tty = record.tty, !tty.isEmpty {
            switch bundleId {
            case "com.apple.Terminal":
                if selectTerminalTab(tty: tty) { return }
            case "com.googlecode.iterm2":
                if selectITermSession(tty: tty) { return }
            default:
                break
            }
        }

        // Fallback: bring the whole app to the front.
        activateApp(bundleId: bundleId)
    }

    /// Maps the `TERM_PROGRAM` value recorded at hook time to an app bundle id.
    static func bundleId(forTermProgram termProgram: String?) -> String? {
        switch termProgram {
        case "Apple_Terminal":        return "com.apple.Terminal"
        case "iTerm.app":             return "com.googlecode.iterm2"
        case "WarpTerminal":          return "dev.warp.Warp-Stable"
        case "vscode":                return "com.microsoft.VSCode"
        case "WaveTerm", "waveterm":  return "dev.commandline.waveterm"
        default:                      return nil
        }
    }

    /// Activates (or launches) the app by bundle id without using deprecated APIs.
    private func activateApp(bundleId: String?) {
        guard let bundleId,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
    }

    private func selectTerminalTab(tty: String) -> Bool {
        runAppleScriptBool("""
        tell application "Terminal"
          activate
          repeat with w in windows
            repeat with t in tabs of w
              if tty of t is "\(tty)" then
                set selected tab of w to t
                set index of w to 1
                return true
              end if
            end repeat
          end repeat
        end tell
        return false
        """)
    }

    private func selectITermSession(tty: String) -> Bool {
        runAppleScriptBool("""
        tell application "iTerm2"
          activate
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if tty of s is "\(tty)" then
                  select w
                  select t
                  select s
                  return true
                end if
              end repeat
            end repeat
          end repeat
        end tell
        return false
        """)
    }

    /// Runs an AppleScript that returns a boolean; any error degrades to false.
    private func runAppleScriptBool(_ source: String) -> Bool {
        guard let script = NSAppleScript(source: source) else { return false }
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if err != nil { return false }
        return result.booleanValue
    }
}
