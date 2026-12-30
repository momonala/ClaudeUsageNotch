import Foundation

/// A complete snapshot of Claude's quota windows at a moment in time.
/// The notch UI consumes one of these and binds compact + expanded views to it.
struct ServiceUsageSnapshot: Hashable {
    let sessionWindow: UsageWindow              // 5-hour rolling session
    var weeklyWindow: UsageWindow? = nil        // 7-day window
    var weeklySonnetWindow: UsageWindow? = nil  // 7-day Sonnet sub-window (Pro plans)
    var weeklyFableWindow: UsageWindow? = nil   // 7-day Fable sub-window
    var creditWindow: UsageWindow? = nil        // Monthly usage-credit pool (Team plans)
    let capturedAt: Date

    /// Every window this snapshot carries, session first.
    var allWindows: [UsageWindow] {
        [sessionWindow, weeklyWindow, weeklySonnetWindow, weeklyFableWindow, creditWindow].compactMap { $0 }
    }
}
