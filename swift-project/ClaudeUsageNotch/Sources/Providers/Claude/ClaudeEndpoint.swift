import Foundation

/// The endpoints Claude Code itself uses to read plan usage and refresh its token.
///
/// These endpoints are NOT public API. They may change without notice.
enum ClaudeEndpoint {
    /// Usage for an OAuth token (`sk-ant-oat…`).
    static let oauthUsage  = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    /// The `refresh_token` grant. Endpoint and client id both come from the Claude
    /// Code binary; the client id is the CLI's public one, not a secret.
    static let oauthToken    = URL(string: "https://platform.claude.com/v1/oauth/token")!
    static let oauthClientID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"

    /// Headers the Claude Code CLI sends for the OAuth usage endpoint.
    static func oauthUsageHeaders(token: String) -> [String: String] {
        [
            "Authorization":  "Bearer \(token)",
            "Accept":         "application/json",
            "Content-Type":   "application/json",
            "anthropic-beta": "oauth-2025-04-20",
            "User-Agent":     "claude-code/2.1.69"
        ]
    }
}
