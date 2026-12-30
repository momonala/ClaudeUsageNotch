import Foundation

/// The endpoints Claude Code itself uses to read plan usage.
///
/// These endpoints are NOT public API. They may change without notice.
enum ClaudeEndpoint {
    /// Usage for an OAuth token (`sk-ant-oat…`).
    static let oauthUsage  = URL(string: "https://api.anthropic.com/api/oauth/usage")!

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
