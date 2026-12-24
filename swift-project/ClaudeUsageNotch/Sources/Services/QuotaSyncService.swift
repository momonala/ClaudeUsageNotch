import Foundation

/// Pushes the real, provider-reported quota percentages to the sync server on
/// every poll: the source of the charts' "% Quota" view.
///
/// Fire-and-forget: each snapshot is self-contained, so a dropped POST loses
/// one sample and needs no retry cursor, unlike `HistorySyncService`. Disabled
/// when `apiBaseURL` is empty.
@MainActor
enum QuotaSyncService {
    static func push(_ snapshot: ServiceUsageSnapshot, settings: AppSettings) {
        guard let url = settings.apiURL(path: "api/quota_snapshots") else { return }
        let payloads = snapshot.allWindows.map { payload(for: $0, capturedAt: snapshot.capturedAt) }
        Task { await post(payloads, to: url) }
    }

    private static func payload(for window: UsageWindow, capturedAt: Date) -> QuotaSnapshotPayload {
        QuotaSnapshotPayload(
            windowType:  window.type.rawValue,
            timestamp:   capturedAt,
            percentUsed: window.percentUsed,
            resetsAt:    window.resetAt
        )
    }

    private static func post(_ payloads: [QuotaSnapshotPayload], to url: URL) async {
        do {
            try await SyncServer.post(payloads, to: url)
        } catch {
            NSLog("[ClaudeUsageNotch] quota sync POST failed: \(error.localizedDescription)")
        }
    }
}
