import Foundation

/// Whether the stored credentials work, when usage last synced, and whether a
/// sync is in flight.
struct ConnectionState: Hashable {
    enum Credentials: Hashable {
        case notConfigured
        case expired
        case connected(lastSync: Date?)
    }

    enum Event: Hashable {
        case started(hasCredentials: Bool)
        case credentialsSaved
        case refreshRequested
        case synced(at: Date)
        case failed(ProviderError)
    }

    enum Effect: Hashable {
        case notifyCredentialsExpired
    }

    var credentials: Credentials
    var isSyncing: Bool

    static let notConfigured = ConnectionState(credentials: .notConfigured)

    init(credentials: Credentials, isSyncing: Bool = false) {
        self.credentials = credentials
        self.isSyncing = isSyncing
    }

    var isConnected: Bool {
        if case .connected = credentials { return true }
        return false
    }

    var lastSyncedAt: Date? {
        guard !isSyncing, case .connected(let at) = credentials else { return nil }
        return at
    }

    @discardableResult
    mutating func reduce(_ event: Event) -> Effect? {
        switch event {
        case .started(let hasCredentials):
            if !hasCredentials {
                credentials = .notConfigured
            } else if !isConnected {
                credentials = .connected(lastSync: nil)
            }
            return nil

        case .credentialsSaved:
            if !isConnected { credentials = .connected(lastSync: nil) }
            return nil

        case .refreshRequested:
            isSyncing = true
            return nil

        case .synced(let at):
            credentials = .connected(lastSync: at)
            isSyncing = false
            return nil

        case .failed(let error):
            let wasConnected = isConnected
            isSyncing = false
            switch error {
            case .missingCredentials: credentials = .notConfigured
            case .unauthorized:       credentials = .expired
            default:                  if wasConnected { credentials = .connected(lastSync: nil) }
            }
            return wasConnected && error == .unauthorized ? .notifyCredentialsExpired : nil
        }
    }
}
