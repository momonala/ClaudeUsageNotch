import Foundation
import Combine

enum ExpandedMode: Equatable {
    case usage, analytics, settings
}

@MainActor
final class AppState: ObservableObject {
    private static let notchUIHiddenKey = "claudeusagenotch.notchUIHidden"

    @Published var connection: ConnectionState = .notConfigured

    @Published var snapshot: ServiceUsageSnapshot?
    @Published var incident: ServiceIncident?

    @Published var notchPhase: NotchPhase = .collapsed
    @Published var isNotchUIHidden = UserDefaults.standard.bool(forKey: notchUIHiddenKey) {
        didSet { UserDefaults.standard.set(isNotchUIHidden, forKey: Self.notchUIHiddenKey) }
    }
    @Published var showOnboarding: Bool = false
    @Published var expandedMode: ExpandedMode = .usage

    @Published var agentStatus: AgentStatus = .idle

    /// See `FrontmostAppService`. Defaults to true so a broken observer can't
    /// silently empty the notch.
    @Published var isWorkHostFrontmost: Bool = true

    // MARK: - Convenience

    var sessionPercent: Double { snapshot?.sessionWindow.effectivePercentUsed() ?? 0 }
    var sessionResetString: String? { snapshot?.sessionWindow.timeToResetString() }
    var isAtSessionLimit: Bool { sessionPercent >= 1.0 }
    /// Reset countdown for the compact pill's label slot.
    var sessionResetCompactString: String? { snapshot?.sessionWindow.timeToReset(.compact) }

    /// Whether the compact pill draws its bars and percentages at all. Gates
    /// the readout alone — the pill's shape and status ring stay either way.
    var showsCompactContent: Bool { isWorkHostFrontmost && !isNotchUIHidden }

    var activeIncident: ServiceIncident? {
        guard let i = incident, i.level.isActive else { return nil }
        return i
    }
}
