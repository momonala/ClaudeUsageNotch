import SwiftUI

/// Checks that Claude Code's login works, and offers the notification switch.
struct OnboardingView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var appSettings: AppSettings
    let onCredentialsSaved: () -> Void

    private enum Check: Equatable {
        case checking, connected, failed(String)
    }

    @State private var check: Check = .checking

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                RetroMascot(size: 32)
                Text("ClaudeUsageNotch")
                    .font(Theme.displayFont)
                    .foregroundColor(Theme.textPrimary)
            }
            connectionRow
            Toggle("Usage alerts", isOn: $appSettings.notificationsEnabled)
                .toggleStyle(.switch)
                .tint(Theme.accentWarm)
                .foregroundColor(Theme.textPrimary)
            HStack {
                Button("Check again") { Task { await checkConnection() } }
                    .disabled(check == .checking)
                Spacer()
                Button("Done") { appState.showOnboarding = false }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .task { await checkConnection() }
    }

    private var connectionRow: some View {
        HStack(spacing: 8) {
            switch check {
            case .checking:
                ProgressView().controlSize(.small)
                Text("Claude Code login")
            case .connected:
                Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.statusHealthy)
                Text("Claude Code login connected")
            case .failed(let reason):
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.statusWarning)
                Text("Claude Code login: \(reason)")
            }
        }
        .font(Theme.bodyFont)
        .foregroundColor(Theme.textPrimary)
    }

    private func checkConnection() async {
        check = .checking
        do {
            appState.snapshot = try await ClaudeProvider().fetchUsage()
            onCredentialsSaved()
            check = .connected
        } catch {
            check = .failed((error as? ProviderError)?.description ?? error.localizedDescription)
        }
    }
}
