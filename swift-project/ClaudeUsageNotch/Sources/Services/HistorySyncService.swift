import Foundation
import Combine

/// Pushes locally-parsed `UsageRecord`s to the sync server on a timer.
///
/// Disabled entirely when `apiBaseURL` is empty. The `lastSyncedAt` cursor only
/// advances once every batch succeeds, so a failed POST is retried on the next tick; the
/// server dedupes by `request_id`, making retries safe.
@MainActor
final class HistorySyncService {
    private let settings: AppSettings
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var isSyncing = false

    /// Claude Code can write a line some time after its timestamp, so each sync looks back a
    /// little further than the last one ended.
    private static let overlap: TimeInterval = 600
    /// Keeps each POST well under the server's 5 MB body limit.
    private static let batchSize = 2000

    private static let lastSyncedKey = "claudeusagenotch.lastSyncedAt"

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        // Reschedule when the interval changes, or the URL settles (debounced so we
        // don't fire a sync on every keystroke while the user types the URL).
        let urlChanges = settings.$apiBaseURL.dropFirst()
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .map { _ in () }
        let intervalChanges = settings.$syncIntervalSeconds.dropFirst().map { _ in () }

        urlChanges.merge(with: intervalChanges)
            .sink { [weak self] in self?.reschedule() }
            .store(in: &cancellables)

        reschedule()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func reschedule() {
        timer?.invalidate()
        guard settings.syncEnabled else { return }

        timer = Timer.scheduledTimer(
            withTimeInterval: settings.syncIntervalSeconds, repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.syncNow() }
        }
        Task { await syncNow() }
    }

    private var lastSyncedAt: Date {
        get {
            let t = UserDefaults.standard.double(forKey: Self.lastSyncedKey)
            return t > 0 ? Date(timeIntervalSince1970: t) : .distantPast
        }
        set { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: Self.lastSyncedKey) }
    }

    private func syncNow() async {
        guard let url = settings.apiURL(path: "api/records") else { return }
        // A slow scan/POST can overlap the next timer tick (or a settings-change
        // reschedule); both would read the same cursor and push overlapping batches.
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let syncStart = Date()
        let since = lastSyncedAt.addingTimeInterval(-Self.overlap)
        let records = await Task.detached(priority: .utility) {
            LocalHistoryReader.read(since: since)
        }.value

        do {
            for start in stride(from: 0, to: records.count, by: Self.batchSize) {
                let batch = records[start..<min(start + Self.batchSize, records.count)]
                try await SyncServer.post(Array(batch), to: url)
            }
            lastSyncedAt = syncStart
        } catch {
            NSLog("[ClaudeUsageNotch] sync POST failed: \(error.localizedDescription)")
        }
    }
}
