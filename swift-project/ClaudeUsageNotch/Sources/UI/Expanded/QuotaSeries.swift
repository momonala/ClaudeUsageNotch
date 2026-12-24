import Foundation

/// One point on a usage chart: tokens in the bucket, and the quota percentage
/// in force at that moment.
struct TimeBucket: Identifiable {
    let id: Date
    let tokens: Int
    let quotaPct: Double
}

/// A window's chart data: the plotted points plus the resets drawn over them.
struct QuotaSeries {
    let buckets: [TimeBucket]
    let resets: [Date]

    /// Session and weekly charts: each reading's percentage is held over the token buckets that follow it.
    init(tokens: [AnalyticsData.TokenBucket], readings: [AnalyticsData.QuotaReading], now: Date = Date()) {
        var upcoming = readings[...]
        var held: AnalyticsData.QuotaReading?
        buckets = tokens.map { bucket in
            while let next = upcoming.first, next.timestamp <= bucket.timestamp {
                held = upcoming.removeFirst()
            }
            // A reading says nothing about usage after its own window has reset.
            let isCurrent = held?.resetsAt.map { bucket.timestamp < $0 } ?? true
            return TimeBucket(id: bucket.timestamp, tokens: bucket.tokens,
                              quotaPct: isCurrent ? (held?.percentUsed ?? 0) * 100 : 0)
        }
        resets = Self.resets(in: readings, now: now)
    }

    /// Credits chart: no token counts, so each reading is its own point.
    init(readings: [AnalyticsData.QuotaReading], now: Date = Date()) {
        buckets = readings.map { TimeBucket(id: $0.timestamp, tokens: 0, quotaPct: $0.percentUsed * 100) }
        resets = Self.resets(in: readings, now: now)
    }

    /// Every past reset, plus only the latest future one: early resets leave stale future times behind.
    private static func resets(in readings: [AnalyticsData.QuotaReading], now: Date) -> [Date] {
        let past = Set(readings.compactMap(\.resetsAt).filter { $0 <= now }).sorted()
        let next = readings.last { ($0.resetsAt ?? .distantPast) > now }?.resetsAt
        return past + [next].compactMap { $0 }
    }
}
