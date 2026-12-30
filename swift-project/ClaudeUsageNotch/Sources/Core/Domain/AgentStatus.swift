import Foundation

/// Aggregated state of local Claude Code CLI sessions, fed by
/// `agent-status-hook/hook.py` via hooks configured in `~/.claude/settings.json`.
/// `agent-status-hook/transitions.json` pins which hook event leads to which case.
enum AgentStatus: Hashable {
    case idle
    case completed
    case working
    case needsInput

    /// Most-actionable status wins: a session waiting on the user should never
    /// be hidden behind another session that's merely working, and a finished
    /// session's pulse never masks one that's still going.
    static func aggregate(_ statuses: [AgentStatus]) -> AgentStatus {
        if statuses.contains(.needsInput) { return .needsInput }
        if statuses.contains(.working) { return .working }
        if statuses.contains(.completed) { return .completed }
        return .idle
    }

    static func current(from entries: some Sequence<AgentSessionEntry>, now: TimeInterval) -> AgentStatus {
        aggregate(entries.map { $0.status(at: now) })
    }
}

/// One session's entry in the shared status file.
struct AgentSessionEntry: Decodable {
    /// The status values the hook writes. A finished turn is written as `idle`
    /// with event `Stop`.
    enum Reported: String, Decodable {
        case idle
        case working
        case needsInput
    }

    private static let stopEvent = "Stop"
    private static let staleAfter: TimeInterval = 180
    private static let completedWithin: TimeInterval = 30

    let status: Reported
    let event: String
    let ts: TimeInterval

    /// Entries that stopped reporting without a `Stop`/`SessionEnd` (a killed
    /// terminal) read as idle, so a dead session can't hold `working` forever.
    func status(at now: TimeInterval) -> AgentStatus {
        let age = now - ts
        switch status {
        case .idle:
            return event == Self.stopEvent && age <= Self.completedWithin ? .completed : .idle
        case .working:
            return age <= Self.staleAfter ? .working : .idle
        case .needsInput:
            return age <= Self.staleAfter ? .needsInput : .idle
        }
    }
}
