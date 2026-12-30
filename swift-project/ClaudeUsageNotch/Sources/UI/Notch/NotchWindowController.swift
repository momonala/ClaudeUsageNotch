import SwiftUI
import AppKit
import Combine

/// Owns the borderless, non-activating NSPanel that hosts the notch UI.
///
/// Hover is polled rather than tracked: `NSTrackingArea.mouseExited` is
/// unreliable on non-activating panels during resize, and global event monitors
/// only see *other* apps' events.
@MainActor
final class NotchWindowController: NSObject {
    private let panel: NSPanel
    private let appState: AppState
    private let appSettings: AppSettings
    private var hostingController: NSHostingController<RootNotchView>?
    private var cancellables = Set<AnyCancellable>()
    private var hoverTimer: Timer?
    private var clickOutsideMonitor: Any?

    private enum Layout {
        static let expandedHeightThreshold: CGFloat = 80
        /// Slack around the expanded frame, so a hairline miss along the card's
        /// edge doesn't collapse the panel.
        static let expandedHoverGrow: CGFloat = 4
        /// Trimmed from each side of the compact hover target: the flanking menu
        /// bar items are a pointer's width away.
        static let compactHoverInsetX: CGFloat = 20
        static let compactHoverInsetBottom: CGFloat = 5

        static let expandPhase1Duration: TimeInterval = 0.16
        static let expandPhase2Delay:    TimeInterval = 0.12
        static let expandPhase2Duration: TimeInterval = 0.30
        static let collapseDuration:     TimeInterval = 0.22
    }

    // Every panel height includes `ScreenUtils.notchHeight`: the panel is anchored
    // at the screen's top edge, so that much of it hides inside the hardware cutout.

    /// The pill plus `AgentStatusGlow.outset` of margin, always reserved so the
    /// window doesn't resize whenever an agent starts or stops working.
    private var compactSize: NSSize {
        let extraRows = appSettings.optionalWindows(for: appState.snapshot).count
        let strip = appState.showsCompactContent ? Theme.compactStripHeight(extraRows: extraRows) : 0
        return NSSize(
            width: ScreenUtils.notchWidth + AgentStatusGlow.outset * 2,
            height: ScreenUtils.notchHeight + strip + AgentStatusGlow.outset
        )
    }

    private var expandedSize: NSSize {
        let mode = appState.expandedMode
        return NSSize(
            width: ExpandedPanelGeometry.width(for: mode),
            height: ScreenUtils.notchHeight
                + ExpandedPanelGeometry.windowContentHeight(
                    for: mode, extraCards: appSettings.optionalWindows(for: appState.snapshot).count)
        )
    }

    init(appState: AppState, appSettings: AppSettings) {
        self.appState = appState
        self.appSettings = appSettings
        self.panel = KeyablePanel(
            contentRect: NSRect(
                origin: .zero,
                size: NSSize(width: ScreenUtils.notchWidth + AgentStatusGlow.outset * 2, height: 30)
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        // .popUpMenu (101) outranks the menu bar compositor (mainMenu = 24), which
        // is required to render inside the notch area.
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.isOpaque         = false
        panel.backgroundColor  = .clear
        panel.hasShadow        = false  // SwiftUI views manage their own shadows
        panel.isMovable        = false
        panel.isMovableByWindowBackground = false
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        // The notch UI is permanently dark; unpinned, Light Mode would draw
        // near-black stock labels on pure black.
        panel.appearance = NSAppearance(named: .darkAqua)

        appState.$notchPhase
            .removeDuplicates { $0.isExpanded == $1.isExpanded && $0.isPinned == $1.isPinned }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] phase in self?.applyPhase(phase) }
            .store(in: &cancellables)

        appState.$expandedMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.appState.notchPhase.isExpanded else { return }
                self.applyPhase(self.appState.notchPhase)
            }
            .store(in: &cancellables)

        let panelSizeInputs: [AnyPublisher<Void, Never>] = [
            appState.$snapshot.map { _ in }.eraseToAnyPublisher(),
            appState.$isWorkHostFrontmost.map { _ in }.eraseToAnyPublisher(),
            appState.$isNotchUIHidden.map { _ in }.eraseToAnyPublisher(),
            appSettings.$showsFable.map { _ in }.eraseToAnyPublisher(),
            appSettings.$showsCredits.map { _ in }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(panelSizeInputs)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.resizeIfNeeded() }
            .store(in: &cancellables)
    }

    /// `deinit` alone is unreliable — AppKit can keep an on-screen window alive,
    /// leaving a ghost pill behind.
    func teardown() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        if let m = clickOutsideMonitor {
            NSEvent.removeMonitor(m)
            clickOutsideMonitor = nil
        }
        cancellables.removeAll()
        panel.orderOut(nil)
        panel.contentView = nil
        hostingController = nil
    }

    func present() {
        let root = RootNotchView(appState: appState, appSettings: appSettings, controller: self)
        let hosting = NSHostingController(rootView: root)
        hosting.view.wantsLayer = true
        self.hostingController = hosting
        panel.contentView = hosting.view

        applyPhase(appState.notchPhase)
        panel.orderFrontRegardless()

        startHoverTimer()
        startClickOutsideMonitor()
    }

    // MARK: - Click-outside to dismiss

    private func startClickOutsideMonitor() {
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.appState.notchPhase.isPinned else { return }
                if !self.panel.frame.contains(NSEvent.mouseLocation) {
                    self.send(.clickedOutside)
                }
            }
        }
    }

    // MARK: - Hover polling

    private func startHoverTimer() {
        let timer = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollHover() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    /// Tight while compact so passing traffic doesn't trip the pill, forgiving
    /// while expanded so the card doesn't collapse under the pointer.
    private var hoverHitRect: NSRect {
        let frame = panel.frame
        guard appState.notchPhase.isExpanded else { return compactHoverHitRect(in: frame) }
        return frame.insetBy(dx: -Layout.expandedHoverGrow, dy: -Layout.expandedHoverGrow)
    }

    /// The hardware cutout itself, and nothing below it: the strip hangs over
    /// ordinary window content, so treating it as a target would expand the panel
    /// whenever the pointer travels up to a title bar. Cutout-less screens use
    /// the strip instead.
    private func compactHoverHitRect(in frame: NSRect) -> NSRect {
        // Insets run from the pill's edges, not the panel's, which is wider by the
        // status ring's margin.
        let insetX = Layout.compactHoverInsetX + AgentStatusGlow.outset
        let x = frame.minX + insetX
        let width = max(0, frame.width - insetX * 2)
        let notchHeight = min(ScreenUtils.notchHeight, frame.height)
        guard notchHeight > 0 else {
            let insetBottom = Layout.compactHoverInsetBottom + AgentStatusGlow.outset
            return NSRect(x: x,
                          y: frame.minY + insetBottom,
                          width: width,
                          height: frame.height - insetBottom)
        }
        return NSRect(x: x, y: frame.maxY - notchHeight, width: width, height: notchHeight)
    }

    private func pollHover() {
        send(.pointer(inside: hoverHitRect.contains(NSEvent.mouseLocation)))
    }

    // MARK: - State transitions

    /// Assigns only on a real change: the hover poll sends an event every tick,
    /// and each `@Published` write re-renders every view observing `AppState`.
    func send(_ event: NotchPhase.Event) {
        var next = appState.notchPhase
        next.reduce(event)
        guard next != appState.notchPhase else { return }
        appState.notchPhase = next
    }

    // MARK: - Layout

    /// The size the panel should have right now, ignoring any animation under way.
    private var targetSize: NSSize {
        appState.notchPhase.isExpanded ? expandedSize : compactSize
    }

    private func resizeIfNeeded() {
        let target = targetSize
        guard abs(panel.frame.width - target.width) > 0.5
            || abs(panel.frame.height - target.height) > 0.5 else { return }
        animate(to: target, duration: 0.25, timing: .easeInEaseOut)
    }

    private func applyPhase(_ phase: NotchPhase) {
        let isExpanding = phase.isExpanded
                       && panel.frame.height < (ScreenUtils.notchHeight + Layout.expandedHeightThreshold)

        guard isExpanding else {
            animate(to: targetSize, duration: Layout.collapseDuration, timing: .easeInEaseOut)
            return
        }

        // Stretch width first (pill → wide strip), then drop the height.
        let midSize = NSSize(width: expandedSize.width, height: compactSize.height)
        animate(to: midSize, duration: Layout.expandPhase1Duration, timing: .easeOut)
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.expandPhase2Delay) { [weak self] in
            // The pointer can leave during the first phase, which collapses the panel.
            guard let self, self.appState.notchPhase.isExpanded else { return }
            self.animate(to: self.targetSize, duration: Layout.expandPhase2Duration, timing: .easeInEaseOut)
        }
    }

    private func animate(to size: NSSize, duration: TimeInterval, timing: CAMediaTimingFunctionName) {
        let origin = ScreenUtils.topCenteredOrigin(forPanelSize: size)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: timing)
            panel.animator().setFrame(NSRect(origin: origin, size: size), display: true)
        }
    }
}
