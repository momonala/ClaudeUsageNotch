import Foundation

/// Reads the plan's usage with Claude Code's own OAuth token.
final class ClaudeProvider {
    func fetchUsage() async throws -> ServiceUsageSnapshot {
        guard let credential = ClaudeOAuthCredential.current() else {
            throw ProviderError.missingCredentials
        }
        guard !credential.isLikelyExpired else { throw ProviderError.unauthorized }
        return try ClaudeUsageMapper.snapshot(fromJSON: await getUsage(token: credential.accessToken))
    }

    private func getUsage(token: String) async throws -> Data {
        var request = URLRequest(url: ClaudeEndpoint.oauthUsage,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.allHTTPHeaderFields = ClaudeEndpoint.oauthUsageHeaders(token: token)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw ProviderError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ProviderError.unknown("non-HTTP response")
        }
        switch http.statusCode {
        case 200..<300: return data
        case 401, 403:  throw ProviderError.unauthorized
        case 429:       throw ProviderError.rateLimited
        case 500...:    throw ProviderError.server(http.statusCode)
        default:        throw ProviderError.unknown("HTTP \(http.statusCode)")
        }
    }
}
