import Foundation
import Combine

/// Persisted user preferences. Separate from AppState (runtime) to avoid
/// triggering usage-data observers on settings-only changes.
@MainActor
final class AppSettings: ObservableObject {
    /// Stored names. They outlive property renames: changing one resets that preference.
    private enum Key: String {
        case pollInterval   = "claudeusagenotch.pollIntervalSeconds"
        case notifications  = "claudeusagenotch.notificationsEnabled"
        case thresholds     = "claudeusagenotch.thresholds"
        case apiBaseURL     = "claudeusagenotch.apiBaseURL"
        case syncInterval   = "claudeusagenotch.syncIntervalSeconds"
        case showAgentPulse = "claudeusagenotch.showAgentStatusPulse"
        case showsFable     = "claudeusagenotch.showFableInCompact"
        case showsCredits   = "claudeusagenotch.showCreditsInCompact"
    }

    /// Fractions of a usage window that can fire a notification. The settings
    /// pane offers exactly these, so a default always has a control.
    static let availableThresholds: [Double] = [0.25, 0.5, 0.75, 0.9, 1.0]

    @Published var pollIntervalSeconds: TimeInterval = 300 { didSet { save(pollIntervalSeconds, .pollInterval) } }
    @Published var notificationsEnabled = true { didSet { save(notificationsEnabled, .notifications) } }
    @Published var thresholds = AppSettings.availableThresholds { didSet { save(thresholds, .thresholds) } }

    /// Base URL of the sync server, e.g. `http://raspberrypi.local:5014`. Empty disables sync.
    @Published var apiBaseURL = "http://localhost:5014" { didSet { save(apiBaseURL, .apiBaseURL) } }
    @Published var syncIntervalSeconds: TimeInterval = 600 { didSet { save(syncIntervalSeconds, .syncInterval) } }

    /// Perimeter glow reflecting local Claude Code session status. See `agent-status-hook/`.
    @Published var showAgentStatusPulse = true { didSet { save(showAgentStatusPulse, .showAgentPulse) } }
    @Published var showsFable = true { didSet { save(showsFable, .showsFable) } }
    @Published var showsCredits = true { didSet { save(showsCredits, .showsCredits) } }

    /// Not persisted: the source of truth is `SMAppService.mainApp.status`,
    /// synced into this property at launch (see AppDelegate.syncLaunchAtLoginState).
    @Published var launchAtLogin = false

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load(\.pollIntervalSeconds, .pollInterval)
        load(\.notificationsEnabled, .notifications)
        load(\.thresholds, .thresholds)
        load(\.apiBaseURL, .apiBaseURL)
        load(\.syncIntervalSeconds, .syncInterval)
        load(\.showAgentStatusPulse, .showAgentPulse)
        load(\.showsFable, .showsFable)
        load(\.showsCredits, .showsCredits)
    }

    private func load<Value>(_ property: ReferenceWritableKeyPath<AppSettings, Value>, _ key: Key) {
        guard let stored = defaults.object(forKey: key.rawValue) as? Value else { return }
        self[keyPath: property] = stored
    }

    private func save(_ value: Any, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    // MARK: - Optional windows

    /// The Fable window, unless the user has hidden it.
    func fableWindow(for snapshot: ServiceUsageSnapshot?) -> UsageWindow? {
        showsFable ? snapshot?.weeklyFableWindow : nil
    }

    /// The usage-credits window, unless the user has hidden it.
    func creditWindow(for snapshot: ServiceUsageSnapshot?) -> UsageWindow? {
        showsCredits ? snapshot?.creditWindow : nil
    }

    /// The windows above that are present, each an extra row in the compact pill
    /// and an extra card in the expanded panel.
    func optionalWindows(for snapshot: ServiceUsageSnapshot?) -> [UsageWindow] {
        [fableWindow(for: snapshot), creditWindow(for: snapshot)].compactMap { $0 }
    }

    // MARK: - Sync server

    /// The sync server's base URL, or a path under it. Nil when sync is off or
    /// the address doesn't parse.
    func apiURL(path: String? = nil) -> URL? {
        let base = apiBaseURL.trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty, let url = URL(string: base) else { return nil }
        return path.map { url.appendingPathComponent($0) } ?? url
    }

    var syncEnabled: Bool { apiURL() != nil }
}
