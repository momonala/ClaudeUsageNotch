import XCTest
@testable import ClaudeUsageNotch

private let noon = parseISO8601("2026-06-11T12:00:00Z")!

private func minutes(_ count: Double) -> Date { noon.addingTimeInterval(count * 60) }

// MARK: - Transcript reading

final class LocalHistoryReaderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("project"),
                                                withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func line(id: String, at timestamp: String, type: String = "assistant") -> String {
        """
        {"type":"\(type)","requestId":"\(id)","timestamp":"\(timestamp)","sessionId":"s1","cwd":"/code/app",\
        "message":{"model":"claude-opus-5-6","usage":{"input_tokens":1,"output_tokens":2,\
        "cache_creation_input_tokens":3,"cache_read_input_tokens":4,"cache_creation":{"ephemeral_1h_input_tokens":3}}}}
        """
    }

    private func write(_ lines: [String], to name: String, modified: Date) throws {
        let file = folder.appendingPathComponent("project/\(name)")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    }

    func test_read_returnsAssistantLinesFromSinceOnwards() throws {
        try write([
            line(id: "old", at: "2026-06-11T11:59:59.000Z"),
            line(id: "new", at: "2026-06-11T12:00:00.000Z"),
            line(id: "user", at: "2026-06-11T12:01:00.000Z", type: "user"),
            "not json",
        ], to: "a.jsonl", modified: minutes(1))

        let records = LocalHistoryReader.read(since: noon, in: folder)

        XCTAssertEqual(records.map(\.requestId), ["new"])
        XCTAssertEqual(records.first?.outputTokens, 2)
        XCTAssertEqual(records.first?.ephemeral1hTokens, 3)
    }

    func test_read_skipsFilesNotModifiedSince() throws {
        try write([line(id: "a", at: "2026-06-11T12:01:00.000Z")], to: "stale.jsonl", modified: minutes(-1))
        try write([line(id: "b", at: "2026-06-11T12:01:00.000Z")], to: "fresh.jsonl", modified: minutes(1))

        XCTAssertEqual(LocalHistoryReader.read(since: noon, in: folder).map(\.requestId), ["b"])
    }

    func test_read_missingFolder_isEmpty() {
        XCTAssertTrue(LocalHistoryReader.read(since: noon, in: folder.appendingPathComponent("none")).isEmpty)
    }
}

// MARK: - Quota series

final class QuotaSeriesTests: XCTestCase {
    private func reading(_ minute: Double, _ percent: Double, resetsAt: Double?) -> AnalyticsData.QuotaReading {
        .init(timestamp: minutes(minute), percentUsed: percent, resetsAt: resetsAt.map(minutes))
    }

    private let tokens = (0..<5).map { AnalyticsData.TokenBucket(timestamp: minutes(Double($0)), tokens: $0) }

    func test_readingsAreHeldUntilTheNextOneAndDropToZeroAfterTheirReset() {
        let series = QuotaSeries(
            tokens: tokens,
            readings: [reading(1, 0.4, resetsAt: 3), reading(3.5, 0.1, resetsAt: 300)],
            now: minutes(4))

        XCTAssertEqual(series.buckets.map(\.quotaPct), [0, 40, 40, 0, 10])
        XCTAssertEqual(series.buckets.map(\.tokens), [0, 1, 2, 3, 4])
    }

    func test_resets_areEachPastOneOnceThenOnlyTheLatestFutureOne() {
        let series = QuotaSeries(
            readings: [reading(0, 0.4, resetsAt: 3), reading(1, 0.5, resetsAt: 3),
                       reading(3, 0.1, resetsAt: 200), reading(4, 0.1, resetsAt: 300)],
            now: minutes(5))

        XCTAssertEqual(series.resets, [minutes(3), minutes(300)])
    }
}

// MARK: - Server response

final class AnalyticsDecodingTests: XCTestCase {
    func test_decodesTheServersFieldNames() throws {
        let item = #"{"label": "Opus 5.6", "tokens": 5, "cost": 1.5, "fraction": 0.5}"#
        let point = #"{"date": "2026-06-10T22:00:00.000Z", "value": 2, "baseline": 1}"#
        let reading = #"{"timestamp": "2026-06-11T12:00:00.000Z", "percent_used": 0.4, "resets_at": null}"#
        let bucket = #"{"timestamp": "2026-06-11T12:00:00.000Z", "tokens": 7}"#
        let json = """
        {"costs": {"session": 1, "today": 2, "week": 3, "month": 4, "lifetime": 5},
         "daily_average": {"cost": 6, "sessions": 7}, "unpriced_models": ["x"], "cache_hit_rate": 0.9,
         "token_types": [\(item)], "models": [\(item)], "projects": [], "skills": [],
         "cost_series": [\(point)], "session_series": [\(point)], "hourly_activity": [{"hour": 3, "value": 1.5, "baseline": 1}],
         "session_buckets": [\(bucket)], "weekly_buckets": [],
         "session_baseline": [{"timestamp": "2026-06-11T12:00:00.000Z", "percent_used": 0.2, "tokens": 1.5}], "weekly_baseline": [], "session_quota_history": [\(reading)],
         "weekly_quota_history": [], "credit_quota_history": []}
        """
        let data = try SyncServer.decoder.decode(AnalyticsData.self, from: Data(json.utf8))

        XCTAssertEqual(data.costs.lifetime, 5)
        XCTAssertEqual(data.models.first?.label, "Opus 5.6")
        XCTAssertEqual(data.sessionBuckets.first?.timestamp, noon)
        XCTAssertEqual(data.sessionQuotaHistory.first?.percentUsed, 0.4)
        XCTAssertEqual(data.sessionBaseline.first?.percentUsed, 0.2)
        XCTAssertNil(data.sessionQuotaHistory.first?.resetsAt)
    }
}

// MARK: - Window projection

final class UsageWindowProjectionTests: XCTestCase {
    private func session(usedPercent: Double, resetsInMinutes: Double) -> UsageWindow {
        UsageWindow(type: .session, percentUsed: usedPercent, resetAt: minutes(resetsInMinutes))
    }

    func test_projection_extendsTheCurrentPaceToTheReset() throws {
        let halfway = session(usedPercent: 0.3, resetsInMinutes: 150)
        XCTAssertEqual(try XCTUnwrap(halfway.projectedPercentAtReset(now: noon)), 0.6, accuracy: 0.001)
    }

    func test_projection_isNilEarlyInTheWindow() {
        XCTAssertNil(session(usedPercent: 0.05, resetsInMinutes: 290).projectedPercentAtReset(now: noon))
    }

    func test_startedAt_isTheLastResetOnceTheWindowHasEnded() {
        XCTAssertEqual(session(usedPercent: 0.3, resetsInMinutes: 60).startedAt(now: noon), minutes(-240))
        XCTAssertEqual(session(usedPercent: 0.3, resetsInMinutes: -10).startedAt(now: noon), minutes(-10))
    }
}
