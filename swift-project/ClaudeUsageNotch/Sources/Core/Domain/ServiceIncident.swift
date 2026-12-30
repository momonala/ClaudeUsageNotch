import Foundation

/// Severity of a provider's current service status, mapped from statuspage.io's
/// `status.indicator` field.
enum IncidentLevel: String {
    case none
    case minor
    case major
    case critical
    case maintenance

    /// Anything missing or unexpected reads as no incident.
    init(indicator: String?) {
        self = indicator.flatMap { IncidentLevel(rawValue: $0.lowercased()) } ?? .none
    }

    /// True when there's an active incident worth badging in the UI.
    var isActive: Bool { self != .none }

    var defaultSummary: String {
        switch self {
        case .none:        return "All systems operational"
        case .minor:       return "Minor service issue"
        case .major:       return "Major outage"
        case .critical:    return "Critical outage"
        case .maintenance: return "Under maintenance"
        }
    }
}

/// What Claude's status page currently reports.
struct ServiceIncident: Hashable {
    let level: IncidentLevel
    let summary: String
}
