import Foundation
import Combine

/// Polls Claude's statuspage.io page on a slow cadence and publishes incidents.
/// Independent of auth — outages are public.
final class IncidentMonitor {
    static let shared = IncidentMonitor()
    private init() {}

    let incidentPublisher = PassthroughSubject<ServiceIncident, Never>()

    private var task: Task<Void, Never>?

    private static let pollInterval: TimeInterval = 300
    private static let statusURL = URL(string: "https://status.anthropic.com/api/v2/status.json")!

    private struct StatusPageDTO: Decodable {
        struct Status: Decodable {
            let indicator: String?
            let description: String?
        }
        let status: Status
    }

    func start() {
        stop()
        task = Task { [weak self] in
            while !Task.isCancelled {
                if let incident = await Self.fetchIncident() {
                    self?.incidentPublisher.send(incident)
                }
                try? await Task.sleep(for: .seconds(Self.pollInterval))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private static func fetchIncident() async -> ServiceIncident? {
        var request = URLRequest(url: statusURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        guard
            let (data, response) = try? await URLSession.shared.data(for: request),
            let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
            let status = try? JSONDecoder().decode(StatusPageDTO.self, from: data).status
        else { return nil }

        let level = IncidentLevel(indicator: status.indicator)
        let summary = status.description.flatMap { $0.isEmpty ? nil : $0 } ?? level.defaultSummary
        return ServiceIncident(level: level, summary: summary)
    }
}
