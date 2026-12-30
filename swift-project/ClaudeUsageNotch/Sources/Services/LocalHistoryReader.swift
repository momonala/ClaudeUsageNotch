import Foundation

/// Reads Claude Code's local transcripts.
enum LocalHistoryReader {
    static let transcriptsFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/projects")

    /// Assistant lines timestamped at or after `since`. Files not modified since then are skipped unread.
    static func read(since: Date, in folder: URL = transcriptsFolder) -> [UsageRecord] {
        transcripts(in: folder, modifiedSince: since).flatMap { file -> [UsageRecord] in
            guard let transcript = try? Data(contentsOf: file, options: .mappedIfSafe) else { return [] }
            return autoreleasepool {
                transcript.split(separator: UInt8(ascii: "\n"))
                    .filter { $0.range(of: assistantMarker) != nil }
                    .compactMap { parseAssistantLine($0, since: since) }
            }
        }
    }

    /// Most of a transcript is user and tool lines; checking the bytes first avoids parsing them as JSON.
    private static let assistantMarker = Data(#""assistant""#.utf8)

    private static func transcripts(in folder: URL, modifiedSince since: Date) -> [URL] {
        let files = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        return (files?.compactMap { $0 as? URL } ?? []).filter { file in
            guard file.pathExtension == "jsonl" else { return false }
            let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return modified.map { $0 >= since } ?? true
        }
    }

    private static func parseAssistantLine(_ data: Data, since: Date) -> UsageRecord? {
        guard
            let obj       = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            obj["type"] as? String == "assistant",
            obj["isApiErrorMessage"] as? Bool != true,
            let requestId = obj["requestId"] as? String,
            let tsStr     = obj["timestamp"] as? String,
            let timestamp = iso8601Millis.date(from: tsStr),
            timestamp >= since,
            let message   = obj["message"] as? [String: Any],
            let usage     = message["usage"] as? [String: Any]
        else { return nil }

        let cacheCreation = usage["cache_creation"] as? [String: Any]

        return UsageRecord(
            requestId:            requestId,
            sessionId:            obj["sessionId"]  as? String,
            timestamp:            timestamp,
            cwd:                  obj["cwd"] as? String ?? "",
            gitBranch:            obj["gitBranch"]  as? String,
            model:                message["model"]  as? String ?? "unknown",
            attributionSkill:     obj["attributionSkill"] as? String,
            isSidechain:          obj["isSidechain"] as? Bool ?? false,
            inputTokens:          usage["input_tokens"]                as? Int ?? 0,
            outputTokens:         usage["output_tokens"]               as? Int ?? 0,
            cacheCreationTokens:  usage["cache_creation_input_tokens"] as? Int ?? 0,
            cacheReadTokens:      usage["cache_read_input_tokens"]     as? Int ?? 0,
            ephemeral1hTokens:    cacheCreation?["ephemeral_1h_input_tokens"] as? Int ?? 0
        )
    }
}
