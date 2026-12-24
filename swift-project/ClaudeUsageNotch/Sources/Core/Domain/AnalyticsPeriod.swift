import Foundation

/// The period picker's choices. Raw values are both the labels and what the server expects.
enum AnalyticsPeriod: String, CaseIterable {
    case day     = "1D"
    case week    = "7D"
    case month   = "30D"
    case allTime = "All"

    /// Width of one point on the per-period charts.
    var slot: Calendar.Component {
        switch self {
        case .day:          return .hour
        case .week, .month: return .day
        case .allTime:      return .month
        }
    }

    var slotLabel: String {
        switch self {
        case .day:          return "HOUR"
        case .week, .month: return "DAY"
        case .allTime:      return "MONTH"
        }
    }
}
