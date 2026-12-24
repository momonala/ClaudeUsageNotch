import SwiftUI
import Charts

// MARK: - Charts

/// Session and weekly windows: tokens or quota percentage over time, with resets and the expected pace.
struct QuotaChart: View {
    let series: QuotaSeries
    let baseline: [AnalyticsData.WindowBaseline]
    let window: UsageWindow?
    let showsQuota: Bool
    let axis: TimeAxis

    var body: some View {
        let expected = window?.expectedProgress()
        let isOverPace = expected.map { (window?.effectivePercentUsed() ?? 0) > $0 } ?? false
        Chart {
            ForEach(baseline) { point in
                BaselineLine(x: .value("Time", point.timestamp),
                             y: .value("Usage", showsQuota ? point.percentUsed * 100 : point.tokens))
            }
            ForEach(series.buckets) { bucket in
                AreaLine(x: .value("Time", bucket.id),
                         y: .value("Usage", showsQuota ? bucket.quotaPct : Double(bucket.tokens)))
            }
            ForEach(series.resets, id: \.self) { ResetRule(at: $0) }
            if showsQuota, let expected {
                RuleMark(y: .value("Expected", expected * 100))
                    .foregroundStyle((isOverPace ? Theme.statusWarning : Theme.statusHealthy).opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartXAxis { axis.marks }
        .chartYAxis {
            valueAxis { showsQuota ? String(format: "%.1f%%", $0) : "\(Int($0.rounded()))" }
        }
    }
}

struct CreditChart: View {
    let series: QuotaSeries

    var body: some View {
        Chart {
            ForEach(series.buckets) { bucket in
                AreaLine(x: .value("Time", bucket.id), y: .value("% Used", bucket.quotaPct), interpolation: .stepEnd)
            }
            ForEach(series.resets, id: \.self) { ResetRule(at: $0) }
        }
        .chartYScale(domain: 0...100)
        .chartXAxis { TimeAxis(unit: .day, every: 5, format: .dateTime.day()).marks }
        .chartYAxis { valueAxis { String(format: "%.0f%%", $0) } }
    }
}

struct HourlyActivityChart: View {
    let values: [AnalyticsData.HourlyValue]

    var body: some View {
        Chart(values) { hour in
            BaselineLine(x: .value("Hour", hour.hour), y: .value("Requests", hour.baseline))
            AreaLine(x: .value("Hour", hour.hour), y: .value("Requests", hour.value))
        }
        .chartXScale(domain: 0...23)
        .chartXAxis {
            AxisMarks(values: Array(stride(from: 0, through: 23, by: 3))) { value in
                AxisGridLine().foregroundStyle(Theme.stroke)
                if let hour = value.as(Int.self) {
                    AxisValueLabel(String(format: "%02d", hour)).font(.axis).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .chartYAxis { valueAxis { $0 == $0.rounded() ? "\(Int($0))" : String(format: "%.1f", $0) } }
    }
}

/// Cost or sessions per hour, day or month of the selected period.
struct PeriodChart: View {
    let values: [AnalyticsData.DatedValue]
    let period: AnalyticsPeriod
    let label: (Double) -> String?

    var body: some View {
        Chart(values) { value in
            BaselineLine(x: .value("Time", value.date, unit: period.slot), y: .value("Value", value.baseline))
            AreaLine(x: .value("Time", value.date, unit: period.slot), y: .value("Value", value.value))
        }
        .chartXAxis { TimeAxis.for(period).marks }
        .chartYAxis { valueAxis(label: label) }
    }
}

// MARK: - Marks

private struct AreaLine<X: Plottable>: ChartContent {
    let x: PlottableValue<X>
    let y: PlottableValue<Double>
    var interpolation: InterpolationMethod = .catmullRom

    private static var fill: LinearGradient {
        LinearGradient(colors: [Theme.accentWarm.opacity(0.55), Theme.accentWarm.opacity(0.05)],
                       startPoint: .top, endPoint: .bottom)
    }

    var body: some ChartContent {
        AreaMark(x: x, y: y)
            .foregroundStyle(Self.fill)
            .interpolationMethod(interpolation)
        LineMark(x: x, y: y, series: .value("Line", "actual"))
            .foregroundStyle(Theme.accentWarm)
            .lineStyle(StrokeStyle(lineWidth: 1.5))
            .interpolationMethod(interpolation)
    }
}

/// Normal usage, drawn faintly behind the actual line.
private struct BaselineLine<X: Plottable>: ChartContent {
    let x: PlottableValue<X>
    let y: PlottableValue<Double>

    var body: some ChartContent {
        LineMark(x: x, y: y, series: .value("Line", "baseline"))
            .foregroundStyle(Color.white.opacity(0.45))
            .lineStyle(StrokeStyle(lineWidth: 1.25))
            .interpolationMethod(.monotone)
    }
}

private struct ResetRule: ChartContent {
    let at: Date

    var body: some ChartContent {
        RuleMark(x: .value("Reset", at))
            .foregroundStyle(Color.green.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
    }
}

// MARK: - Axes

private extension Font {
    static let axis = Font.system(size: 8, design: .rounded)
}

struct TimeAxis {
    let unit: Calendar.Component
    var every = 1
    let format: Date.FormatStyle

    static let hourOfDay = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted))

    static func `for`(_ period: AnalyticsPeriod) -> TimeAxis {
        switch period {
        case .day:     return TimeAxis(unit: .hour, every: 2, format: hourOfDay)
        case .week:    return TimeAxis(unit: .day, format: .dateTime.day())
        case .month:   return TimeAxis(unit: .day, every: 3, format: .dateTime.day())
        case .allTime: return TimeAxis(unit: .month, format: .dateTime.month(.abbreviated))
        }
    }

    @AxisContentBuilder
    var marks: some AxisContent {
        AxisMarks(values: .stride(by: unit, count: every)) { _ in
            AxisGridLine().foregroundStyle(Theme.stroke)
            AxisValueLabel(format: format).font(.axis).foregroundStyle(Theme.textSecondary)
        }
    }
}

@AxisContentBuilder
private func valueAxis(label: @escaping (Double) -> String?) -> some AxisContent {
    AxisMarks(values: .automatic(desiredCount: 3)) { value in
        AxisGridLine().foregroundStyle(Theme.stroke)
        if let text = value.as(Double.self).flatMap(label) {
            AxisValueLabel(text).font(.axis).foregroundStyle(Theme.textSecondary)
        }
    }
}
