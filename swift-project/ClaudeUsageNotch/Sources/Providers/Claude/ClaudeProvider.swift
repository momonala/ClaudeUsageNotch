import Foundation

/// Reads the plan's usage with Claude Code's own OAuth token.
final class ClaudeProvider {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchUsage() async throws -> ServiceUsageSnapshot {
        guard let credential = ClaudeOAuthCredential.current() else {
            throw ProviderError.missingCredentials
        }
        guard !credential.isLikelyExpired else { throw ProviderError.unauthorized }
        let data = try await getUsage(token: credential.accessToken)
        do {
            return try ClaudeUsageMapper.snapshot(from: JSONDecoder().decode(ClaudeUsageDTO.self, from: data))
        } catch let error as ProviderError {
            throw error
        } catch {
            throw ProviderError.decoding(error.localizedDescription)
        }
    }

    private func getUsage(token: String) async throws -> Data {
        var request = URLRequest(url: ClaudeEndpoint.oauthUsage,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.allHTTPHeaderFields = ClaudeEndpoint.oauthUsageHeaders(token: token)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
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
