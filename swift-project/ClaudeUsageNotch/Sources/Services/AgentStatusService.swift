import Foundation
import Combine

/// Polls the status file `agent-status-hook/hook.py` writes to and publishes
/// the aggregated `AgentStatus` across all local Claude Code sessions.
final class AgentStatusService {
    static let shared = AgentStatusService()
    private init() {}

    let statusPublisher = PassthroughSubject<AgentStatus, Never>()

    private var task: Task<Void, Never>?
    private static let pollInterval: TimeInterval = 1.5

    private static let statusFileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ClaudeUsageNotch/agent-status.json")
    }()

    func start() {
        stop()
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.statusPublisher.send(Self.readStatus())
                try? await Task.sleep(for: .seconds(Self.pollInterval))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// No status file means genuinely idle. A file that won't decode is a
    /// truncated write or a hook bug, so it's logged rather than swallowed as
    /// another idle reading.
    private static func readStatus() -> AgentStatus {
        guard let data = try? Data(contentsOf: statusFileURL) else { return .idle }
        do {
            let entries = try JSONDecoder().decode([String: AgentSessionEntry].self, from: data)
            return AgentStatus.current(from: entries.values, now: Date().timeIntervalSince1970)
        } catch {
            NSLog("[ClaudeUsageNotch] undecodable agent status file: \(error.localizedDescription)")
            return .idle
        }
    }
}
