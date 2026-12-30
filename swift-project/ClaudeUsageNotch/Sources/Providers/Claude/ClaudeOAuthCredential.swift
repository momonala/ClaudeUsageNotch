import Foundation

/// Claude Code's OAuth credential, from its Keychain item.
///
/// Read-only: only Claude Code refreshes it, so an expired token stays expired until
/// Claude Code next runs.
struct ClaudeOAuthCredential {
    let accessToken: String
    let expiresAt: Date

    var isLikelyExpired: Bool { expiresAt < Date().addingTimeInterval(30) }

    static func current() -> ClaudeOAuthCredential? {
        KeychainReader.read(service: "Claude Code-credentials").flatMap(parse(from:))
    }

    static func parse(from data: Data) -> ClaudeOAuthCredential? {
        guard let oauth = try? JSONDecoder().decode(KeychainItem.self, from: data).claudeAiOauth,
              !oauth.accessToken.isEmpty else { return nil }
        return ClaudeOAuthCredential(
            accessToken: oauth.accessToken,
            expiresAt: Date(timeIntervalSince1970: oauth.expiresAt / 1000)
        )
    }

    private struct KeychainItem: Decodable {
        let claudeAiOauth: OAuth

        struct OAuth: Decodable {
            let accessToken: String
            /// Milliseconds since the epoch.
            let expiresAt: Double
        }
    }
}
