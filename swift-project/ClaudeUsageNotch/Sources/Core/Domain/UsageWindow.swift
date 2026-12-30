import Foundation

/// Which of Claude's quota windows a usage reading belongs to.
/// Raw values are the sync server's `window_type`.
enum UsageWindowType: String {
    case session     // 5-hour rolling window
    case weekly      // 7-day window
    case weeklyModel // 7-day Sonnet sub-window (Pro plans)
    case weeklyFable // 7-day Fable sub-window
    case monthly     // Monthly usage-credit pool (Team plans)
}

/// Health classification derived from percent used + reset proximity.
enum UsageStatus {
    case healthy
    case warning
    case critical
    case unknown
}

/// One rolling usage window inside a snapshot.
///
/// `percentUsed` is normalized to 0...1. `usedAmount`/`limitAmount` are only
/// reported for the dollar-denominated `.monthly` credit pool.
struct UsageWindow: Hashable {
    let type: UsageWindowType
    let percentUsed: Double          // 0.0 ... 1.0+
    var usedAmount: Double? = nil
    var limitAmount: Double? = nil
    var resetAt: Date? = nil

    /// Cutoffs for the color/health classification, distinct from
    /// `AppSettings.thresholds`, which drives notifications.
    static let warningThreshold  = 0.7
    static let criticalThreshold = 0.9

    var status: UsageStatus {
        if percentUsed >= Self.criticalThreshold { return .critical }
        if percentUsed >= Self.warningThreshold  { return .warning }
        return .healthy
    }

    var isAtLimit: Bool { percentUsed >= 1.0 }

    func hasResetPassed(now: Date = Date()) -> Bool {
        guard let resetAt else { return false }
        return now >= resetAt
    }

    /// The last polled value, optimistically zeroed once `resetAt` has passed
    /// so the UI isn't pinned to a stale pre-reset value until the next poll.
    func effectivePercentUsed(now: Date = Date()) -> Double {
        hasResetPassed(now: now) ? 0 : percentUsed
    }

    func effectiveStatus(now: Date = Date()) -> UsageStatus {
        hasResetPassed(now: now) ? .healthy : status
    }

    var windowDuration: TimeInterval {
        switch type {
        case .session:              return 5 * 3600
        case .weekly, .weeklyModel, .weeklyFable: return 7 * 24 * 3600
        case .monthly:              return 30 * 24 * 3600
        }
    }

    /// How far through the rolling window elapsed time has taken us (0…1).
    /// Nil when the reset time is unknown.
    func expectedProgress(now: Date = Date()) -> Double? {
        guard let resetAt else { return nil }
        let elapsed = windowDuration - resetAt.timeIntervalSince(now)
        return min(1, max(0, elapsed / windowDuration))
    }

    /// Percent used at reset if the current pace holds. Nil early in the window, when a
    /// little usage would project to a wild number.
    func projectedPercentAtReset(now: Date = Date()) -> Double? {
        guard let progress = expectedProgress(now: now), progress >= 0.1 else { return nil }
        return effectivePercentUsed(now: now) / progress
    }

    /// When the current window began, or the last one's end if no new window has been polled yet.
    func startedAt(now: Date = Date()) -> Date? {
        guard let resetAt else { return nil }
        return hasResetPassed(now: now) ? resetAt : resetAt.addingTimeInterval(-windowDuration)
    }

    /// Components are floored in both widths: "2h" means at least two hours to
    /// go, never less.
    enum CountdownWidth {
        /// Two units where they help: "1h 12m", "3d 4h".
        case short
        /// Largest unit only, to fit the same slot the pill's "%" readout uses.
        case compact
    }

    func timeToReset(_ width: CountdownWidth, now: Date = Date()) -> String? {
        guard let resetAt else { return nil }
        let interval = resetAt.timeIntervalSince(now)
        guard interval > 0 else { return width == .compact ? "now" : "soon" }

        let totalMinutes = Int(interval / 60)
        let totalHours   = totalMinutes / 60
        let (days, hours, minutes) = (totalHours / 24, totalHours % 24, totalMinutes % 60)

        if days > 0  { return width == .compact || hours == 0 ? "\(days)d" : "\(days)d \(hours)h" }
        if hours > 0 { return width == .compact || minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m" }
        return "\(max(minutes, 1))m"
    }

    func timeToResetString(now: Date = Date()) -> String? {
        guard let resetAt else { return nil }
        guard resetAt > now else { return "Resetting…" }
        return timeToReset(.short, now: now).map { "Resets in \($0)" }
    }

    func resetAtLabel() -> String? {
        guard let resetAt else { return nil }
        return type == .session
            ? Self.resetTimeFormatter.string(from: resetAt)
            : Self.resetDateFormatter.string(from: resetAt)
    }

    private static let resetTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    private static let resetDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM, h:mm a"
        return f
    }()
}
