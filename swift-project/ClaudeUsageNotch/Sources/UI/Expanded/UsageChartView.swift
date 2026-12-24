import SwiftUI

/// Analytics mode of the expanded panel: charts on the left, cost breakdowns on the right.
struct UsageChartView: View {
    @ObservedObject var appState: AppState
    let appSettings: AppSettings

    private enum Content {
        case loading
        case failed(String)
        case loaded(AnalyticsData, at: Date)
    }

    /// Outlives the view, which is torn down whenever the pointer leaves the panel.
    @MainActor private static var cache: [AnalyticsPeriod: (data: AnalyticsData, at: Date)] = [:]
    private static let cacheLifetime: TimeInterval = 60

    private static let leftWidth:  CGFloat = 690
    private static let rightWidth: CGFloat = 355

    @State private var content = Content.loading
    @State private var period = AnalyticsPeriod.month
    @State private var showsQuota = true

    var body: some View {
        Group {
            switch content {
            case .loading:
                ProgressView().scaleEffect(0.7)
            case .failed(let message):
                Text(message)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Theme.textSecondary)
            case .loaded(let data, let loadedAt):
                VStack(spacing: 0) {
                    header(data)
                    divider.padding(.top, 9)
                    HStack(alignment: .top, spacing: 10) {
                        charts(data).frame(width: Self.leftWidth)
                        Rectangle().fill(Theme.stroke).frame(width: 1)
                        breakdowns(data).frame(width: Self.rightWidth)
                    }
                    divider.padding(.top, 6)
                    footer(data, loadedAt: loadedAt)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 6)
        .task(id: period) { await load() }
    }

    private func load() async {
        if let cached = Self.cache[period], Date().timeIntervalSince(cached.at) < Self.cacheLifetime {
            content = .loaded(cached.data, at: cached.at)
            return
        }
        guard let baseURL = appSettings.apiURL() else {
            content = .failed("No sync server")
            return
        }
        content = .loading
        do {
            let data = try await SyncServer.fetchAnalytics(
                period: period, sessionSince: appState.snapshot?.sessionWindow.startedAt(), baseURL: baseURL)
            Self.cache[period] = (data, Date())
            content = .loaded(data, at: Date())
        } catch {
            guard !Task.isCancelled else { return }
            NSLog("[ClaudeUsageNotch] analytics failed: \(error.localizedDescription)")
            content = .failed(error.localizedDescription)
        }
    }

    // MARK: - Header and footer

    private func header(_ data: AnalyticsData) -> some View {
        HStack(spacing: 8) {
            Picker("", selection: $period) {
                ForEach(AnalyticsPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
            Picker("", selection: $showsQuota) {
                Text("Tokens").tag(false)
                Text("% Quota").tag(true)
            }
            .fixedSize()
            Spacer(minLength: 0)
            CostSection(costs: data.costs)
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
    }

    private func footer(_ data: AnalyticsData, loadedAt: Date) -> some View {
        HStack {
            if !data.unpricedModels.isEmpty {
                Text("No price: \(data.unpricedModels.joined(separator: ", "))")
                    .foregroundColor(Theme.statusWarning)
            }
            Spacer()
            Text("updated \(loadedAt.formatted(.dateTime.hour().minute().second()))")
                .foregroundColor(Theme.textSecondary)
        }
        .font(.system(size: 9, design: .monospaced))
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    // MARK: - Left column

    private func charts(_ data: AnalyticsData) -> some View {
        let session = appState.snapshot?.sessionWindow
        let weekly  = appState.snapshot?.weeklyWindow
        let average = data.dailyAverage
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                section("SESSION · 5H", window: session, height: 108) {
                    QuotaChart(series: QuotaSeries(tokens: data.sessionBuckets, readings: data.sessionQuotaHistory),
                               baseline: data.sessionBaseline,
                               window: session, showsQuota: showsQuota,
                               axis: TimeAxis(unit: .hour, every: 3, format: TimeAxis.hourOfDay))
                }
                divider
                section("WEEK · 7D", window: weekly,
                        detail: weekly?.projectedPercentAtReset().map { "projected \(Int(($0 * 100).rounded()))%" },
                        height: 108) {
                    QuotaChart(series: QuotaSeries(tokens: data.weeklyBuckets, readings: data.weeklyQuotaHistory),
                               baseline: data.weeklyBaseline,
                               window: weekly, showsQuota: showsQuota,
                               axis: TimeAxis(unit: .day, format: .dateTime.weekday(.abbreviated)))
                }
                divider
                section("USAGE BY HOUR · AVG \(period.rawValue)") {
                    HourlyActivityChart(values: data.hourlyActivity)
                }
                divider
                section("SESSIONS PER \(period.slotLabel) · \(period.rawValue)",
                        average30D: String(format: "%.1f", average.sessions)) {
                    PeriodChart(values: data.sessionSeries, period: period) { $0 == $0.rounded() ? "\(Int($0))" : nil }
                }
                divider
                section("API VALUE PER \(period.slotLabel) · \(period.rawValue)", average30D: dollars(average.cost)) {
                    PeriodChart(values: data.costSeries, period: period, label: dollars)
                }
                if let credit = appState.snapshot?.creditWindow {
                    divider
                    section("USAGE CREDITS · MONTH", window: credit, detail: creditAmounts(credit), height: 108) {
                        CreditChart(series: QuotaSeries(readings: data.creditQuotaHistory))
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func creditAmounts(_ window: UsageWindow) -> String? {
        guard let used = window.usedAmount, let limit = window.limitAmount else { return nil }
        return "\(dollars(used)) of \(dollars(limit))"
    }

    private func section(_ title: String, average30D: String, @ViewBuilder chart: () -> some View) -> some View {
        section(title, trailing: {
            analyticsHeader("AVG 30D")
            Text("\(average30D)/day").font(Theme.numericFont).foregroundColor(Theme.textPrimary)
        }, chart: chart)
    }

    private func section(_ title: String, window: UsageWindow?, detail: String? = nil, height: CGFloat,
                         @ViewBuilder chart: () -> some View) -> some View {
        section(title, subtitle: window?.resetAtLabel().map { "· next \($0)" }, height: height, trailing: {
            if let detail { analyticsHeader(detail) }
            if let window {
                Text("\(Int((window.effectivePercentUsed() * 100).rounded()))%")
                    .font(Theme.numericFont)
                    .foregroundColor(window.effectiveStatus().color)
            }
        }, chart: chart)
    }

    private func section(_ title: String, subtitle: String? = nil, height: CGFloat = 88,
                         @ViewBuilder trailing: () -> some View = { EmptyView() },
                         @ViewBuilder chart: () -> some View) -> some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                analyticsHeader(title)
                if let subtitle { analyticsHeader(subtitle).opacity(0.6) }
                Spacer()
                trailing()
            }
            chart().frame(height: height)
        }
    }

    // MARK: - Right column

    private func breakdowns(_ data: AnalyticsData) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                BreakdownSection(title: "TOKENS · \(period.rawValue)", items: data.tokenTypes,
                                 color: BreakdownSection.tokenTypeColor)
                CacheHitRateSection(rate: data.cacheHitRate)
                divider
                BreakdownSection(title: "MODELS · \(period.rawValue)", items: data.models,
                                 color: BreakdownSection.modelColor)
                divider
                BreakdownSection(title: "PROJECTS · \(period.rawValue)", items: data.projects)
                divider
                BreakdownSection(title: "SKILLS · \(period.rawValue)", items: data.skills)
            }
            .padding(.vertical, 8)
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.stroke).frame(height: 0.5)
    }
}
