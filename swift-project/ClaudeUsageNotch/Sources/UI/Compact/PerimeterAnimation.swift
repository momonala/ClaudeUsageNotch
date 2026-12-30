import SwiftUI

/// The moving part of `AgentStatusGlow`, drawn with Core Animation: the window
/// server runs it, whereas a SwiftUI shape rebuilds its path in this app on every
/// display frame for as long as a session is working.
struct PerimeterAnimation: NSViewRepresentable {
    enum Style {
        /// A bright stretch travelling round the perimeter.
        case comet
        /// The whole ring swelling and fading. Weight, not scale: scaling would
        /// float the ring off the black.
        case breath
    }

    let style: Style

    static let breathWidth: CGFloat = 2.7

    func makeNSView(context: Context) -> PerimeterAnimationView { PerimeterAnimationView(style: style) }
    func updateNSView(_ view: PerimeterAnimationView, context: Context) {}
}

final class PerimeterAnimationView: NSView {
    private static let breathTroughWidth: CGFloat = 1.76
    private static let breathDuration: TimeInterval = 1.6

    private static let cometDuration: TimeInterval = 2.2
    /// Share of the perimeter the comet covers.
    private static let cometLength: CGFloat = 0.2
    /// The comet tapers by stacking low-alpha slices around a shared midpoint: a
    /// gradient can't follow a stroke along its path.
    private static let cometSliceCount = 6
    private static let cometSliceAlpha: CGFloat = 0.42

    private let style: PerimeterAnimation.Style
    private let strokes: [CAShapeLayer]
    /// Fixed, so rebuilding the animation on a resize continues it mid-lap.
    private let startTime = CACurrentMediaTime()

    init(style: PerimeterAnimation.Style) {
        self.style = style
        strokes = (0..<(style == .comet ? Self.cometSliceCount : 1)).map { _ in CAShapeLayer() }
        super.init(frame: .zero)
        wantsLayer = true
        for stroke in strokes {
            stroke.fillColor = nil
            layer?.addSublayer(stroke)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// Clicks belong to the pill underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for (index, stroke) in strokes.enumerated() {
                stroke.frame = bounds
                stroke.contentsScale = window?.backingScaleFactor ?? 2
                switch style {
                case .comet:  drawCometSlice(index, on: stroke)
                case .breath: drawBreath(on: stroke)
                }
            }
        }
        CATransaction.commit()
    }

    /// Slice 0 runs the comet's full length and each later one is shorter.
    private func drawCometSlice(_ index: Int, on stroke: CAShapeLayer) {
        let lap = perimeterPath(in: bounds, lineWidth: AgentStatusGlow.ringLineWidth).cgPath
        // Two laps in one path, so a slice crossing the start of the outline is
        // still one continuous range. Positions along it run 0…1 over both laps.
        let twoLaps = CGMutablePath()
        twoLaps.addPath(lap)
        twoLaps.addPath(lap)
        stroke.path = twoLaps
        stroke.lineWidth = AgentStatusGlow.ringLineWidth
        stroke.strokeColor = NSColor(Theme.accentCool).withAlphaComponent(Self.cometSliceAlpha).cgColor

        let length = Self.cometLength * CGFloat(Self.cometSliceCount - index) / CGFloat(Self.cometSliceCount)
        let tail = 1 - (Self.cometLength + length) / 2
        stroke.strokeStart = tail / 2
        stroke.strokeEnd = (tail + length) / 2

        animate(stroke, duration: Self.cometDuration, timing: .linear, autoreverses: false, [
            ("strokeStart", stroke.strokeStart, stroke.strokeStart + 0.5),
            ("strokeEnd", stroke.strokeEnd, stroke.strokeEnd + 0.5),
        ])
    }

    private func drawBreath(on stroke: CAShapeLayer) {
        let (trough, peak) = (Self.breathTroughWidth, PerimeterAnimation.breathWidth)
        stroke.path = perimeterPath(in: bounds, lineWidth: trough).cgPath
        stroke.lineWidth = trough
        stroke.strokeColor = NSColor(Theme.statusWarning).cgColor
        stroke.opacity = 0

        animate(stroke, duration: Self.breathDuration, timing: .easeInEaseOut, autoreverses: true, [
            ("path", stroke.path as Any, perimeterPath(in: bounds, lineWidth: peak).cgPath),
            ("lineWidth", trough, peak),
            ("opacity", 0, 1),
        ])
    }

    private func animate(_ stroke: CAShapeLayer, duration: TimeInterval, timing: CAMediaTimingFunctionName,
                         autoreverses: Bool, _ changes: [(keyPath: String, from: Any, to: Any)]) {
        let group = CAAnimationGroup()
        group.animations = changes.map { change in
            let animation = CABasicAnimation(keyPath: change.keyPath)
            animation.fromValue = change.from
            animation.toValue = change.to
            return animation
        }
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: timing)
        group.autoreverses = autoreverses
        group.repeatCount = .infinity
        group.beginTime = stroke.convertTime(startTime, from: nil)
        // Otherwise it is dropped whenever the layer leaves the screen.
        group.isRemovedOnCompletion = false
        stroke.add(group, forKey: "perimeter")
    }
}
