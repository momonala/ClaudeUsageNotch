import SwiftUI

/// Switches between the compact pill and the expanded panel.
struct RootNotchView: View {
    @ObservedObject var appState: AppState
    let appSettings: AppSettings
    let controller: NotchWindowController

    var body: some View {
        Group {
            if appState.notchPhase.isExpanded {
                ExpandedPanelView(appState: appState, appSettings: appSettings, controller: controller)
                    .transition(.asymmetric(
                        insertion: .identity,
                        removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .top))
                    ))
            } else {
                CompactView(appState: appState, appSettings: appSettings)
                    .onTapGesture { controller.send(.tapped) }
                    .contextMenu {
                        Button {
                            appState.expandedMode = .settings
                            controller.send(.pinRequested)
                        } label: {
                            Label("Settings", systemImage: "gearshape.fill")
                        }
                        Button { NotificationService.shared.sendTest() } label: {
                            Label("Send test notification", systemImage: "bell.fill")
                        }
                        Divider()
                        Button(role: .destructive) {
                            NSApplication.shared.terminate(nil)
                        } label: {
                            Label("Quit ClaudeUsageNotch", systemImage: "power")
                        }
                    }
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.78), value: appState.notchPhase.isExpanded)
    }
}
