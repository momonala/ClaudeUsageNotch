import Foundation
import Combine

/// Owns the polling loop for Claude.
///
/// Consecutive errors double the wait, capped at 5 minutes, which a 429 also
/// forces. Auth failures skip the ramp for a short fixed retry, so a token Claude
/// Code has just refreshed is picked up in seconds.
@MainActor
final class UsageService {
    static let shared = UsageService()
    private init() {}

    let snapshotPublisher = PassthroughSubject<ServiceUsageSnapshot, Never>()
    let errorPublisher    = PassthroughSubject<ProviderError, Never>()

    private static let minInterval: TimeInterval = 60
    private static let maxBackoff: TimeInterval = 300
    private static let authRetryInterval: TimeInterval = 15

    private let provider = ClaudeProvider()
    private var pollTask: Task<Void, Never>?
    private var intervalSeconds: TimeInterval = 300
    private var consecutiveErrors = 0
    private var lastErrorWasAuth = false

    // MARK: - Lifecycle

    /// Fetches now, then every `interval`. Replaces any loop already running.
    func start(interval: TimeInterval) {
        stop()
        intervalSeconds = max(Self.minInterval, interval)
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.fetchOnce()
                try? await Task.sleep(for: .seconds(self.nextWait()))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        clearErrors()
    }

    func refreshNow() {
        clearErrors()
        Task { await fetchOnce() }
    }

    // MARK: - Polling

    private func fetchOnce() async {
        do {
            let snapshot = try await provider.fetchUsage()
            clearErrors()
            snapshotPublisher.send(snapshot)
        } catch {
            // Replacing the loop cancels its request, which isn't a failed poll.
            guard !Task.isCancelled else { return }
            let error = error as? ProviderError ?? .unknown("unexpected")
            recordFailure(error)
            errorPublisher.send(error)
        }
    }

    private func nextWait() -> TimeInterval {
        guard consecutiveErrors > 0 else { return intervalSeconds }
        if lastErrorWasAuth { return Self.authRetryInterval }
        return min(intervalSeconds * pow(2.0, Double(min(consecutiveErrors, 6))), Self.maxBackoff)
    }

    private func recordFailure(_ error: ProviderError) {
        consecutiveErrors += 1
        lastErrorWasAuth = error.isAuthIssue
        if case .rateLimited = error {
            // The smallest n where interval·2ⁿ reaches the cap.
            let doublingsToCap = Int(ceil(log2(Self.maxBackoff / intervalSeconds)))
            consecutiveErrors = max(consecutiveErrors, doublingsToCap)
        }
    }

    private func clearErrors() {
        consecutiveErrors = 0
        lastErrorWasAuth = false
    }
}
