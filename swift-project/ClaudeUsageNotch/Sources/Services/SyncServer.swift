import Foundation

/// HTTP client for the sync server.
enum SyncServer {
    struct ResponseError: LocalizedError {
        let statusCode: Int
        var errorDescription: String? { "HTTP \(statusCode)" }
    }

    static func fetchAnalytics(period: AnalyticsPeriod, sessionSince: Date?, baseURL: URL) async throws -> AnalyticsData {
        var query = [
            URLQueryItem(name: "period", value: period.rawValue),
            URLQueryItem(name: "tz", value: TimeZone.current.identifier),
        ]
        if let sessionSince {
            query.append(URLQueryItem(name: "session_since", value: iso8601Millis.string(from: sessionSince)))
        }
        let url = baseURL.appendingPathComponent("api/analytics").appending(queryItems: query)
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        return try decoder.decode(AnalyticsData.self, from: await send(request))
    }

    static func post(_ body: some Encodable, to url: URL) async throws {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(deviceName, forHTTPHeaderField: "X-Device-Name")
        request.httpBody = try encoder.encode(body)
        _ = try await send(request)
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        var request = request
        authorize(&request)
        let (data, response) = try await URLSession.shared.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else { throw ResponseError(statusCode: statusCode) }
        return data
    }

    // MARK: - Headers

    /// The Computer Name, because `hostName` changes with the network. Percent-encoded: headers
    /// must be ASCII and Computer Names often contain a curly apostrophe.
    private static let deviceName: String = {
        let name = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        return name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "unknown"
    }()

    private static let accessTokenService = "com.claudeusagenotch.server-access"

    /// Cloudflare Access service token, when one is stored.
    private static func authorize(_ request: inout URLRequest) {
        guard let id = KeychainReader.read(service: accessTokenService, account: "client-id"),
              let secret = KeychainReader.read(service: accessTokenService, account: "client-secret") else { return }
        request.setValue(String(decoding: id, as: UTF8.self), forHTTPHeaderField: "CF-Access-Client-Id")
        request.setValue(String(decoding: secret, as: UTF8.self), forHTTPHeaderField: "CF-Access-Client-Secret")
    }

    // MARK: - JSON

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(iso8601Millis.string(from: date))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let date = parseISO8601(raw) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unrecognised timestamp: \(raw)")
            }
            return date
        }
        return decoder
    }()
}
