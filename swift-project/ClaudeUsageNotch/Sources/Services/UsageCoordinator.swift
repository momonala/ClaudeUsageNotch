import Foundation
import Combine

/// Connects the background services to `AppState` and the settings to the services.
/// Owns no UI; only updates published state and fires notifications.
@MainActor
final class UsageCoordinator {
    private let appState: AppState
    private let appSettings: AppSettings
    private let usageService = UsageService.shared
    private let notifications = NotificationService.shared
    private var cancellables = Set<AnyCancellable>()

    init(appState: AppState, appSettings: AppSettings) {
        self.appState = appState
        self.appSettings = appSettings
    }

    func start() {
        observeUsage()
        observeIncidents()
        observeFrontmostApp()
        observeAgentStatus()

        let hasCredentials = ClaudeOAuthCredential.current() != nil
        appState.connection.reduce(.started(hasCredentials: hasCredentials))
        if hasCredentials {
            usageService.start(interval: appSettings.pollIntervalSeconds)
        }
    }

    func stop() {
        usageService.stop()
        FrontmostAppService.shared.stop()
        IncidentMonitor.shared.stop()
        AgentStatusService.shared.stop()
        cancellables.removeAll()
    }

    func onCredentialsSaved() {
        appState.connection.reduce(.credentialsSaved)
        usageService.start(interval: appSettings.pollIntervalSeconds)
    }

    func refreshNow() {
        appState.connection.reduce(.refreshRequested)
        usageService.refreshNow()
    }

    // MARK: - Services → AppState

    private func observeUsage() {
        usageService.snapshotPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handle($0) }
            .store(in: &cancellables)

        usageService.errorPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handle($0) }
            .store(in: &cancellables)

        appSettings.$pollIntervalSeconds
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.usageService.start(interval: $0) }
            .store(in: &cancellables)
    }

    private func handle(_ snapshot: ServiceUsageSnapshot) {
        appState.snapshot = snapshot
        appState.connection.reduce(.synced(at: Date()))
        if appSettings.notificationsEnabled {
            notifications.evaluate(snapshot: snapshot, thresholds: appSettings.thresholds)
        }
        QuotaSyncService.push(snapshot, settings: appSettings)
    }

    private func handle(_ error: ProviderError) {
        guard appState.connection.reduce(.failed(error)) == .notifyCredentialsExpired else { return }
        notifications.send(
            title: "Claude credentials expired",
            body: "Open ClaudeUsageNotch → Settings to reconnect."
        )
    }

    private func observeIncidents() {
        IncidentMonitor.shared.incidentPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.appState.incident = $0 }
            .store(in: &cancellables)
        IncidentMonitor.shared.start()
    }

    private func observeFrontmostApp() {
        FrontmostAppService.shared.isWorkHostFrontmost
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.appState.isWorkHostFrontmost = $0 }
            .store(in: &cancellables)
        FrontmostAppService.shared.start()
    }

    private func observeAgentStatus() {
        AgentStatusService.shared.statusPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.setAgentStatus($0) }
            .store(in: &cancellables)

        // The setting drives the service, not just the glow: no point polling
        // the status file when the pulse is off.
        appSettings.$showAgentStatusPulse
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                if enabled {
                    AgentStatusService.shared.start()
                } else {
                    AgentStatusService.shared.stop()
                    self?.setAgentStatus(.idle)
                }
            }
            .store(in: &cancellables)
    }

    /// Assigns only on a real change: the status file is polled every 1.5 s, and
    /// each `@Published` write re-renders every view observing `AppState`.
    private func setAgentStatus(_ status: AgentStatus) {
        guard appState.agentStatus != status else { return }
        appState.agentStatus = status
    }
}
