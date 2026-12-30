import SwiftUI

/// Expanded notch panel: a black strip overlapping the hardware notch, then the
/// card flush beneath it, which holds the header and one pane per
/// `ExpandedMode`. Every size comes from `ExpandedPanelGeometry`, shared with the
/// window controller.
struct ExpandedPanelView: View {
    @ObservedObject var appState: AppState
    let appSettings: AppSettings
    let controller: NotchWindowController
    @State private var appeared = false

    var body: some View {
        card
            .frame(width: ExpandedPanelGeometry.width(for: appState.expandedMode), height: cardHeight)
            .scaleEffect(appeared ? 1 : 0.90, anchor: .top)
            .opacity(appeared ? 1 : 0)
            .padding(.top, ScreenUtils.notchHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(alignment: .top) {
                Color.black.frame(height: ScreenUtils.notchHeight)
            }
            .task {
                withAnimation(.spring(response: Theme.springResponse, dampingFraction: Theme.springDamping)) {
                    appeared = true
                }
            }
            .background(KeyEventCatcher { key in
                if key == "\u{1B}" { controller.send(.escapePressed) }
            })
    }

    private var card: some View {
        ZStack(alignment: .topLeading) {
            NotchPillShape(topRadius: Theme.panelTopRadius,
                           bottomRadius: Theme.panelBottomRadius)
                .fill(Color.black)
                .shadow(color: .black.opacity(0.55), radius: 28, y: 10)

            VStack(alignment: .leading, spacing: 8) {
                HeaderRow(appState: appState, controller: controller)

                switch appState.expandedMode {
                case .usage:     UsagePane(appState: appState, appSettings: appSettings)
                case .analytics: AnalyticsPane(appState: appState, appSettings: appSettings)
                case .settings:  SettingsPane(appSettings: appSettings, appState: appState)
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .padding([.horizontal, .bottom], Theme.panelContentMargin)
        }
    }

    /// Card height only; the notch overlap and shadow margin are the window's business.
    private var cardHeight: CGFloat {
        ExpandedPanelGeometry.cardHeight(
            for: appState.expandedMode,
            extraCards: appSettings.optionalWindows(for: appState.snapshot).count)
    }
}

private struct KeyEventCatcher: NSViewRepresentable {
    let handler: (String) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = KeyView()
        v.handler = handler
        v.wantsLayer = true
        v.layer?.backgroundColor = .clear
        DispatchQueue.main.async { v.window?.makeFirstResponder(v) }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class KeyView: NSView {
        var handler: ((String) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func keyDown(with event: NSEvent) {
            if let chars = event.charactersIgnoringModifiers { handler?(chars) }
        }
    }
}
