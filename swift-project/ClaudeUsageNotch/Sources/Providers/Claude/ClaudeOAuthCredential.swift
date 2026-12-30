import Foundation

/// Claude Code's OAuth credential, from its credentials file or its Keychain item.
///
/// Read-only: only Claude Code refreshes it, so an expired token stays expired until
/// Claude Code next runs.
struct ClaudeOAuthCredential {
    let accessToken: String
    let expiresAt: Date?

    var isLikelyExpired: Bool {
        guard let exp = expiresAt else { return false }
        return exp < Date().addingTimeInterval(30)
    }

    // MARK: - Reading

    static func current() -> ClaudeOAuthCredential? {
        let blob = fileData() ?? KeychainReader.read(service: "Claude Code-credentials")
        return blob.flatMap(parse(from:))
    }

    // MARK: - Parsing

    static func parse(from data: Data) -> ClaudeOAuthCredential? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let oauth = (json["claudeAiOauth"] as? [String: Any]) ?? json
        let token = (oauth["accessToken"] as? String)
                 ?? (json["claudeAiOauthToken"] as? String)
                 ?? (json["accessToken"] as? String)
                 ?? (json["oauth_token"] as? String)
                 ?? (json["token"] as? String)
        guard let token, !token.isEmpty else { return nil }

        return ClaudeOAuthCredential(
            accessToken: token,
            expiresAt: parseExpiry(from: oauth) ?? parseExpiry(from: json)
        )
    }

    static func parseExpiry(from json: [String: Any]) -> Date? {
        if let value = json["expiresAt"] as? TimeInterval {
            // Claude Code writes ms since epoch; older file formats used seconds. Any
            // plausible ms value is ~1e12, while a seconds value is ~1e9.
            return value > 1_000_000_000_000
                ? Date(timeIntervalSince1970: value / 1000)
                : Date(timeIntervalSince1970: value)
        }
        return parseISO8601(json["expiresAt"] as? String)
    }

    // MARK: - Sources

    /// Claude Code writes `.credentials.json`; the undotted name is the older CLI's.
    private static func filePath() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dotted = home.appendingPathComponent(".claude/.credentials.json")
        return FileManager.default.fileExists(atPath: dotted.path)
            ? dotted
            : home.appendingPathComponent(".claude/credentials.json")
    }

    private static func fileData() -> Data? {
        try? Data(contentsOf: filePath())
    }
}
