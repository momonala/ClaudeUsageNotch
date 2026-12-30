import Foundation

/// The OAuth usage endpoint's response, decoded with `.convertFromSnakeCase`:
/// ```json
/// {
///   "five_hour":         {"utilization": 42.5, "resets_at": "2026-05-18T10:00:00Z"},
///   "seven_day":         {"utilization": 61.0, "resets_at": "2026-05-25T00:00:00Z"},
///   "seven_day_sonnet":  {"utilization": 28.0, "resets_at": "2026-05-25T00:00:00Z"},
///   "limits": [{"kind": "weekly_scoped", "percent": 4, "resets_at": "...",
///               "scope": {"model": {"display_name": "Fable"}}}]
/// }
/// ```
///
/// Per-model weekly limits other than Sonnet only appear under obfuscated
/// top-level keys; the `limits` array names them by model.
struct ClaudeUsageDTO: Decodable {
    let fiveHour:       Window?
    let sevenDay:       Window?
    let sevenDaySonnet: Window?
    let limits:         [Limit]?
    let spend:          Spend?

    struct Window: Decodable {
        let utilization: Double?
        let resetsAt: String?
    }

    struct Limit: Decodable {
        let kind: String?
        let percent: Double?
        let resetsAt: String?
        let scope: Scope?

        struct Scope: Decodable {
            let model: Model?
        }

        struct Model: Decodable {
            let displayName: String?
        }
    }

    /// Org-wide monthly usage-credit pool (Team plans): a dollar budget, not a
    /// rolling percentage window like the ones above.
    struct Spend: Decodable {
        let used: Money?
        let limit: Money?
        let percent: Double?
        let enabled: Bool?

        struct Money: Decodable {
            let amountMinor: Int?
            let exponent: Int?

            /// Minor units (cents) converted to a decimal dollar amount.
            var dollars: Double? {
                amountMinor.map { Double($0) / pow(10.0, Double(exponent ?? 2)) }
            }
        }
    }
}

/// Maps the endpoint's response to the unified domain types.
enum ClaudeUsageMapper {
    static func snapshot(fromJSON data: Data, capturedAt: Date = Date()) throws -> ServiceUsageSnapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let dto: ClaudeUsageDTO
        do {
            dto = try decoder.decode(ClaudeUsageDTO.self, from: data)
        } catch {
            throw ProviderError.decoding(error.localizedDescription)
        }
        guard let session = dto.fiveHour, let sessionPercent = session.utilization else {
            throw ProviderError.decoding("missing five_hour.utilization")
        }
        let fable = dto.limits?.first { $0.kind == "weekly_scoped" && $0.scope?.model?.displayName == "Fable" }

        return ServiceUsageSnapshot(
            sessionWindow: window(.session, percent: sessionPercent, resetsAt: session.resetsAt),
            weeklyWindow: dto.sevenDay.map {
                window(.weekly, percent: $0.utilization, resetsAt: $0.resetsAt)
            },
            weeklySonnetWindow: dto.sevenDaySonnet.map {
                window(.weeklyModel, percent: $0.utilization, resetsAt: $0.resetsAt)
            },
            weeklyFableWindow: fable.map {
                window(.weeklyFable, percent: $0.percent, resetsAt: $0.resetsAt)
            },
            creditWindow: dto.spend.flatMap { creditWindow($0, capturedAt: capturedAt) },
            capturedAt: capturedAt
        )
    }

    private static func window(_ type: UsageWindowType, percent: Double?, resetsAt: String?) -> UsageWindow {
        UsageWindow(type: type, percentUsed: (percent ?? 0) / 100.0, resetAt: parseISO8601(resetsAt))
    }

    private static func creditWindow(_ spend: ClaudeUsageDTO.Spend, capturedAt: Date) -> UsageWindow? {
        guard spend.enabled == true,
              let used = spend.used?.dollars, let limit = spend.limit?.dollars else { return nil }
        return UsageWindow(
            type: .monthly,
            percentUsed: (spend.percent ?? 0) / 100.0,
            usedAmount: used,
            limitAmount: limit,
            resetAt: startOfNextMonth(after: capturedAt)
        )
    }

    /// The API reports no `resets_at` for `spend`; the pool resets on the first
    /// of the next calendar month.
    private static func startOfNextMonth(after date: Date) -> Date? {
        let cal = Calendar.current
        guard let startOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: date)) else { return nil }
        return cal.date(byAdding: .month, value: 1, to: startOfMonth)
    }
}
