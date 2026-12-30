import SwiftUI

/// Settings pane of the expanded notch panel.
///
/// Controls are stock AppKit-backed ones at `.small`, so press feedback,
/// keyboard access and VoiceOver come from the platform. Switches and
/// checkboxes use `NotchToggleStyles`, which exists only because AppKit
/// desaturates its own controls on a panel that never takes key focus.
struct SettingsPane: View {
    @ObservedObject var appSettings: AppSettings
    @ObservedObject var appState: AppState

    /// Set only once the field has been left with a bad value, so the pane
    /// doesn't scold mid-keystroke.
    @State private var urlIsInvalid = false
    @FocusState private var urlFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.settingsGroupSpacing) {
            Text("Settings")
                .font(Theme.settingsTitleFont)
                .foregroundColor(Theme.labelPrimary)

            accountSection
            notificationsSection
            generalSection
            syncSection
        }
    }

    // MARK: - Account

    private var accountSection: some View {
        let account = AccountRow(connection: appState.connection)
        return SettingsSection("Account") {
            SettingsRow(account.label, icon: account.icon, iconTint: account.tint) {
                Button(account.buttonTitle) { appState.showOnboarding = true }
                    .controlSize(.small)
            }
        }
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        SettingsSection("Notifications") {
            switchRow("Usage alerts", isOn: $appSettings.notificationsEnabled)

            Group {
                SettingsRow("Alert at", indented: true) {
                    thresholdCheckboxes
                }

                SettingsRow("Test notification", indented: true) {
                    Button("Send") { NotificationService.shared.sendTest() }
                        .controlSize(.small)
                }
            }
            .disabled(!appSettings.notificationsEnabled)
        }
    }

    /// Multi-select, so checkboxes rather than radio buttons.
    private var thresholdCheckboxes: some View {
        HStack(spacing: 0) {
            ForEach(AppSettings.availableThresholds, id: \.self) { threshold in
                Toggle(isOn: thresholdBinding(threshold)) {
                    // Locale percent formatting can carry a space ("100 %"),
                    // wide enough to wrap inside the fixed slot.
                    Text(threshold.formatted(.percent))
                        .font(Theme.settingsRowFont)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .toggleStyle(.notchCheckbox)
                .frame(width: Theme.settingsCheckboxWidth, alignment: .leading)
            }
        }
    }

    // MARK: - General

    private var generalSection: some View {
        SettingsSection("General") {
            switchRow("Launch at login", isOn: $appSettings.launchAtLogin)
            switchRow("Agent status glow",
                      caption: "Pulse the notch when a session is working or needs input",
                      isOn: $appSettings.showAgentStatusPulse)
            switchRow("Show Fable limit",
                      caption: "Show the weekly Fable limit in the compact bar and the expanded panel",
                      isOn: $appSettings.showsFable)
            switchRow("Show usage credits",
                      caption: "Show usage credits in the compact bar and the expanded panel",
                      isOn: $appSettings.showsCredits)

            SettingsRow("Check usage every") {
                intervalPicker(selection: $appSettings.pollIntervalSeconds,
                               accessibilityLabel: "Check usage every")
            }
        }
    }

    // MARK: - Sync server

    private var syncSection: some View {
        SettingsSection("Sync server", footer: syncFooter) {
            SettingsRow("Address") {
                TextField("http://host:5014", text: $appSettings.apiBaseURL)
                    .textFieldStyle(.roundedBorder)
                    .font(Theme.settingsRowFont)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .focused($urlFieldFocused)
                    .onSubmit { validateURL() }
                    .onChange(of: urlFieldFocused) { _, focused in
                        if focused { urlIsInvalid = false } else { validateURL() }
                    }
                    .accessibilityLabel("Sync server address")
            }

            SettingsRow("Upload every") {
                intervalPicker(selection: $appSettings.syncIntervalSeconds,
                               accessibilityLabel: "Upload every")
            }
            .disabled(!appSettings.syncEnabled)
        }
    }

    private var syncFooter: String? {
        urlIsInvalid ? "Enter a full address including http:// or https://." : nil
    }

    /// An empty address is valid — it's how sync is switched off.
    private func validateURL() {
        let address = appSettings.apiBaseURL.trimmingCharacters(in: .whitespaces)
        urlIsInvalid = !address.isEmpty && !Self.isHTTPAddress(address)
    }

    private static func isHTTPAddress(_ address: String) -> Bool {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && url.host?.isEmpty == false
    }

    // MARK: - Rows

    private func switchRow(_ title: String, caption: String? = nil, isOn: Binding<Bool>) -> some View {
        SettingsRow(title, caption: caption) {
            Toggle("", isOn: isOn)
                .toggleStyle(.notchSwitch)
                .labelsHidden()
                .accessibilityLabel(title)
        }
    }

    // MARK: - Interval pop-up buttons

    private func intervalPicker(selection: Binding<TimeInterval>,
                                accessibilityLabel: String) -> some View {
        Picker("", selection: selection) {
            ForEach(Self.intervalChoices(including: selection.wrappedValue), id: \.self) { seconds in
                Text(Self.intervalLabel(seconds)).tag(seconds)
            }
        }
        .pickerStyle(.menu)
        .controlSize(.small)
        .labelsHidden()
        .frame(width: Theme.settingsControlWidth)
        .accessibilityLabel(accessibilityLabel)
    }

    private static let intervalMinutes: [Int] = [1, 2, 5, 10, 15, 30, 60]

    /// A persisted value outside this list would select no menu item and render
    /// the pop-up button blank, so it's folded in.
    private static func intervalChoices(including current: TimeInterval) -> [TimeInterval] {
        let known = intervalMinutes.map { TimeInterval($0 * 60) }
        guard !known.contains(current) else { return known }
        return (known + [current]).sorted()
    }

    private static let intervalFormatter: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.unitsStyle = .short
        f.allowedUnits = [.hour, .minute]
        return f
    }()

    private static func intervalLabel(_ seconds: TimeInterval) -> String {
        intervalFormatter.string(from: seconds) ?? "\(Int(seconds / 60)) min"
    }

    // MARK: - Thresholds

    /// Kept sorted on write so the stored order matches the order
    /// `NotificationService.evaluate` walks and the order shown here.
    private func thresholdBinding(_ threshold: Double) -> Binding<Bool> {
        Binding(
            get: { appSettings.thresholds.contains(threshold) },
            set: { isOn in
                var next = appSettings.thresholds.filter { $0 != threshold }
                if isOn { next.append(threshold) }
                appSettings.thresholds = next.sorted()
            }
        )
    }
}

// MARK: - Account row content

/// How one auth state presents in the Account row. One switch rather than four
/// parallel ones, so a new `ConnectionState.Credentials` case can't pick up a label without a
/// matching symbol and tint.
private struct AccountRow {
    let label: String
    let icon: String
    let tint: Color
    let buttonTitle: String

    init(connection: ConnectionState) {
        switch connection.credentials {
        case .connected:
            label = "Connected"
            icon = "checkmark.circle.fill"
            tint = Theme.statusHealthy
            buttonTitle = "Reconnect"
        case .expired:
            label = "Credentials expired"
            icon = "exclamationmark.triangle.fill"
            tint = Theme.statusWarning
            buttonTitle = "Sign In"
        case .notConfigured:
            label = "Not signed in"
            icon = "person.crop.circle.badge.questionmark"
            tint = Theme.statusUnknown
            buttonTitle = "Sign In"
        }
    }
}
