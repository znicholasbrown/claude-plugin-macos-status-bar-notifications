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
