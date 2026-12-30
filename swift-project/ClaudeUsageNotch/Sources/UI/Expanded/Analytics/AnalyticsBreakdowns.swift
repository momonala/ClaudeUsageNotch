import SwiftUI

func analyticsHeader(_ label: String) -> some View {
    Text(label)
        .font(Theme.sectionLabelFont)
        .kerning(Theme.sectionLabelKerning)
        .foregroundColor(Theme.textSecondary)
}

func dollars(_ amount: Double) -> String {
    amount < 100 ? String(format: "$%.2f", amount) : String(format: "$%.0f", amount)
}

private func abbreviated(_ count: Int) -> String {
    let count = Double(count)
    if count >= 1e9 { return String(format: "%.1fB", count / 1e9) }
    if count >= 1e6 { return String(format: "%.1fM", count / 1e6) }
    if count >= 1e3 { return String(format: "%.0fK", count / 1e3) }
    return String(format: "%.0f", count)
}

// MARK: - API value

struct CostSection: View {
    let costs: AnalyticsData.Costs

    var body: some View {
        HStack(alignment: .bottom, spacing: 24) {
            analyticsHeader("API VALUE")
            statPill("Session",  costs.session)
            statPill("Today",    costs.today)
            statPill("Week",     costs.week)
            statPill("Month",    costs.month)
            statPill("Lifetime", costs.lifetime)
        }
    }

    private func statPill(_ label: String, _ cost: Double) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(label)
                .font(.system(size: 9, design: .rounded))
                .foregroundColor(Theme.textSecondary)
            Text(dollars(cost))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(Theme.textPrimary)
        }
    }
}

// MARK: - Breakdowns

/// Rows of tokens and cost, with a bar for each row's share of the period's cost.
struct BreakdownSection: View {
    let title: String
    let items: [AnalyticsData.BreakdownItem]
    var color: (String) -> Color = { _ in Theme.accentWarm }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            analyticsHeader(title)
            if items.isEmpty {
                Text("No data").font(Theme.captionFont).foregroundColor(Theme.textSecondary)
            }
            ForEach(items) { item in
                HStack(spacing: 6) {
                    Text(item.label)
                        .font(.system(size: 10, design: .rounded))
                        .foregroundColor(Theme.textLabel)
                        .lineLimit(1)
                        .frame(width: 110, alignment: .leading)
                    FractionBar(fraction: item.fraction, color: color(item.label))
                    valueLabel(abbreviated(item.tokens), color: Theme.textSecondary)
                    valueLabel(dollars(item.cost), color: Theme.textPrimary)
                }
            }
        }
    }

    private func valueLabel(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, design: .monospaced))
            .foregroundColor(color)
            .lineLimit(1)
            .frame(width: 42, alignment: .trailing)
    }
}

extension BreakdownSection {
    static func tokenTypeColor(_ label: String) -> Color {
        switch label {
        case "Output":      return Color(nsColor: .systemPurple)
        case "Cache write": return Color(nsColor: .systemOrange)
        case "Cache read":  return Theme.statusHealthy
        default:            return Theme.accentWarm
        }
    }

    static func modelColor(_ label: String) -> Color {
        if label.hasPrefix("Opus")  { return Color(nsColor: .systemPurple) }
        if label.hasPrefix("Haiku") { return Theme.statusHealthy }
        return Theme.accentWarm
    }
}

struct CacheHitRateSection: View {
    let rate: Double

    var body: some View {
        HStack(spacing: 6) {
            analyticsHeader("CACHE HITS").frame(width: 110, alignment: .leading)
            FractionBar(fraction: rate, color: Theme.statusHealthy)
            Text(String(format: "%.0f%%", rate * 100))
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundColor(Theme.statusHealthy)
                .frame(width: 42, alignment: .trailing)
        }
    }
}

private struct FractionBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule().fill(color).frame(width: max(2, geo.size.width * fraction))
            }
        }
        .frame(height: 5)
    }
}
