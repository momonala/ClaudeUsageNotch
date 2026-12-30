import SwiftUI

/// Usage mode of the expanded panel: status line, then one card per quota window.
struct UsagePane: View {
    @ObservedObject var appState: AppState
    let appSettings: AppSettings

    var body: some View {
        let snapshot = appState.snapshot
        VStack(alignment: .leading, spacing: 8) {
            statusRow
            UsageCard(window: snapshot?.sessionWindow, title: "This session", emphasized: true)
            if let weekly = snapshot?.weeklyWindow {
                UsageCard(window: weekly, title: "This week")
            }
            if let weeklySonnet = snapshot?.weeklySonnetWindow {
                UsageCard(window: weeklySonnet, title: "Weekly Sonnet", subtitle: "Pro plan")
            }
            if let fable = appSettings.fableWindow(for: snapshot) {
                UsageCard(window: fable, title: "Weekly Fable")
            }
            if let credit = appSettings.creditWindow(for: snapshot) {
                UsageCard(window: credit, title: "Usage credits")
            }
        }
    }

    /// Outage and last-synced status share one compact row rather than each
    /// claiming a full-width banner.
    private var statusRow: some View {
        HStack(spacing: 6) {
            if let incident = appState.activeIncident {
                StatusBubble(icon: incident.level.glyph, text: incident.summary, tint: incident.level.tint)
            }
            Spacer(minLength: 0)
            StatusBubble(icon: nil, text: lastUpdatedText, tint: Theme.accentCool)
        }
    }

    private var lastUpdatedText: String {
        if let at = appState.connection.lastSyncedAt {
            let secs = Int(Date().timeIntervalSince(at))
            if secs < 5 { return "Updated just now" }
            return "Updated \(Self.relativeDateFormatter.localizedString(for: at, relativeTo: Date()))"
        }
        if appState.connection.isSyncing { return "Syncing…" }
        return "Not synced"
    }

    private static let relativeDateFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()
}
