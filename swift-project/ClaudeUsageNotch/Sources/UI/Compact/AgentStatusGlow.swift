import SwiftUI

/// Animated ring along the notch's perimeter reflecting local Claude Code
/// session status.
///
/// Strokes lie *outside* the pill's fill, not centred on its edge: the fill is
/// exactly the hardware cutout, so a centred stroke would cover the outermost
/// black. The panel must carry `outset` points of transparent margin on its
/// sides and bottom or the window clips the strokes away.
struct AgentStatusGlow: View {
    let status: AgentStatus

    static let ringLineWidth: CGFloat = 2.47
    private static let ringOpacity: Double = 0.3

    /// Transparent margin the compact panel must carry: the heaviest stroke any
    /// state can put on the perimeter.
    static let outset: CGFloat = max(ringLineWidth, PerimeterAnimation.breathWidth)

    var body: some View {
        Group {
            switch status {
            case .completed:
                ring.fill(Theme.statusHealthy.opacity(0.9))
            case .working:
                ZStack {
                    ring.fill(Theme.accentCool.opacity(Self.ringOpacity))
                    PerimeterAnimation(style: .comet)
                }
            case .needsInput:
                PerimeterAnimation(style: .breath)
            case .idle:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 2), value: status == .completed)
    }

    private var ring: some Shape {
        PerimeterRing().stroke(lineWidth: Self.ringLineWidth)
    }
}

private struct PerimeterRing: Shape {
    func path(in rect: CGRect) -> Path {
        perimeterPath(in: rect, lineWidth: AgentStatusGlow.ringLineWidth)
    }
}

/// The pill's outline pushed `lineWidth / 2` outward inside `rect`, corner radius
/// growing to match so the curve stays parallel to the fill's. The top edge sits
/// behind the camera housing and is not offset.
func perimeterPath(in rect: CGRect, lineWidth: CGFloat) -> Path {
    let inset = AgentStatusGlow.outset - lineWidth / 2
    let ringRect = CGRect(
        x: rect.minX + inset,
        y: rect.minY,
        width: max(0, rect.width - inset * 2),
        height: max(0, rect.height - inset)
    )
    let radius = Theme.compactPillBottomRadius + lineWidth / 2
    return NotchPillShape(topRadius: 0, bottomRadius: radius).path(in: ringRect)
}
