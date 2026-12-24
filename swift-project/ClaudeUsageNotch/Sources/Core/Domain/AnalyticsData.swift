import Foundation

/// The sync server's `GET /api/analytics` response. Costs are what the usage would have cost at
/// Anthropic's API list prices, not what the plan charges.
struct AnalyticsData: Decodable {
    struct Costs: Decodable {
        let session:  Double
        let today:    Double
        let week:     Double
        let month:    Double
        let lifetime: Double
    }

    /// Per day over the last 30 days, idle days included.
    struct DailyAverage: Decodable {
        let cost:     Double
        let sessions: Double
    }

    struct BreakdownItem: Decodable, Identifiable {
        let label:    String
        let tokens:   Int
        let cost:     Double
        let fraction: Double
        var id: String { label }
    }

    struct DatedValue: Decodable, Identifiable {
        let date:     Date
        let value:    Double
        let baseline: Double
        var id: Date { date }
    }

    struct HourlyValue: Decodable, Identifiable {
        let hour:     Int
        let value:    Double
        let baseline: Double
        var id: Int { hour }
    }

    struct TokenBucket: Decodable {
        let timestamp: Date
        let tokens:    Int
    }

    /// Normal usage at an hour of the session or weekly chart.
    struct WindowBaseline: Decodable, Identifiable {
        let timestamp:   Date
        let percentUsed: Double
        let tokens:      Double
        var id: Date { timestamp }
    }

    struct QuotaReading: Decodable {
        let timestamp:   Date
        let percentUsed: Double
        let resetsAt:    Date?
    }

    let costs:          Costs
    let dailyAverage:   DailyAverage
    let unpricedModels: [String]
    let cacheHitRate:   Double

    let tokenTypes: [BreakdownItem]
    let models:     [BreakdownItem]
    let projects:   [BreakdownItem]
    let skills:     [BreakdownItem]

    let costSeries:     [DatedValue]
    let sessionSeries:  [DatedValue]
    let hourlyActivity: [HourlyValue]

    let sessionBuckets:      [TokenBucket]
    let weeklyBuckets:       [TokenBucket]
    let sessionBaseline:     [WindowBaseline]
    let weeklyBaseline:      [WindowBaseline]
    let sessionQuotaHistory: [QuotaReading]
    let weeklyQuotaHistory:  [QuotaReading]
    let creditQuotaHistory:  [QuotaReading]
}
