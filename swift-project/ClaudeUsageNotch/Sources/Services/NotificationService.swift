import Foundation

/// Poll-driven usage notifications. On each snapshot, every quota window's
/// usage is compared to the previous poll:
///
/// - **Going up:** fire when usage crosses a configured threshold not yet
///   notified for this cycle (a high-water mark per window).
/// - **Going down:** usage decreased → window reset → fire a reset banner and
///   clear the mark so the next climb can alert again.
///
/// Deduplication deliberately ignores `resets_at` — Claude shifts that
/// timestamp on every API call.
@MainActor
final class NotificationService {
    static let shared = NotificationService()

    private static let markKey = "com.claudeusagenotch.NotificationService.highWaterMark"
    private static let lastPercentKey = "com.claudeusagenotch.NotificationService.lastPercent"

    /// Injected so tests can run against a throwaway suite: the app bundle is
    /// its own test host, so `.standard` in a test process is the live app's
    /// preferences.
    private let defaults: UserDefaults

    // "claude:session" → highest threshold already notified (0.0 = none)
    private var mark: [String: Double]
    // "claude:session" → usage percent on the previous poll
    private var lastPercent: [String: Double]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mark = defaults.dictionary(forKey: Self.markKey) as? [String: Double] ?? [:]
        lastPercent = defaults.dictionary(forKey: Self.lastPercentKey) as? [String: Double] ?? [:]
    }

    // MARK: - Public API

    func evaluate(snapshot: ServiceUsageSnapshot, thresholds: [Double]) {
        for window in snapshot.allWindows {
            let label = Self.windowLabel(window.type)
            let key = "claude:\(label)"
            let usage = window.percentUsed

            if Self.didWindowReset(previous: lastPercent[key] ?? 0, current: usage) {
                mark[key] = 0
                send(
                    title: "Claude \(label) reset",
                    body: "\(label.capitalized) window reset — now at \(Int(usage * 100))%."
                )
            } else if let crossed = thresholds.filter({ usage >= $0 }).max(), crossed > mark[key] ?? 0 {
                mark[key] = crossed
                let title = crossed >= 1.0
                    ? "Claude \(label) limit reached"
                    : "Claude \(label) \(Int(crossed * 100))% used"
                send(title: title, body: Self.usageBody(window: window, label: label))
            }
            lastPercent[key] = usage
        }
        defaults.set(mark, forKey: Self.markKey)
        defaults.set(lastPercent, forKey: Self.lastPercentKey)
    }

    func send(title: String, body: String) {
        NotificationBannerController.shared.show(title: title, body: body)
    }

    func sendTest() {
        send(title: "ClaudeUsageNotch", body: "Notifications are working.")
    }

    // MARK: - Rules and wording

    /// True when usage dropped to near-zero — an actual reset, not a rolling
    /// window dipping as old usage ages out.
    static func didWindowReset(previous: Double, current: Double) -> Bool {
        current < previous - 0.001 && current < 0.10
    }

    private static func windowLabel(_ type: UsageWindowType) -> String {
        switch type {
        case .session:     return "session"
        case .weekly:      return "weekly"
        case .weeklyModel: return "sonnet"
        case .weeklyFable: return "fable"
        case .monthly:     return "usage credits"
        }
    }

    private static func usageBody(window: UsageWindow, label: String) -> String {
        if window.isAtLimit {
            // The session window running out doesn't stop work: Claude Code
            // falls through to the usage-credit pool.
            let lead = window.type == .session
                ? "Switching to usage credits."
                : "\(label.capitalized) limit reached."
            return window.timeToResetString().map { "\(lead) \($0)." } ?? lead
        }
        let pct = Int(window.percentUsed * 100)
        if let reset = window.timeToResetString() {
            return "\(pct)% of \(label) limit. \(reset)."
        }
        return "\(pct)% of your \(label) limit used."
    }
}
