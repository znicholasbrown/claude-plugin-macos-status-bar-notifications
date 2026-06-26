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
