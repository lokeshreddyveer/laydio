import SwiftUI
import Observation

/// Easing curves for hand-drawn motion (Canvas animations): plain math, no state.
enum OpeningEasing {
    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    static func smoothstep(_ x: Double) -> Double { let t = clamp(x); return t * t * (3 - 2 * t) }
    static func easeOut(_ x: Double) -> Double { let t = clamp(x); return 1 - pow(1 - t, 3) }
    static func easeIn(_ x: Double) -> Double { let t = clamp(x); return t * t * t }
    static func easeInOut(_ x: Double) -> Double { let t = clamp(x); return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
}

/// Whether Laydio's opening is on screen. Nothing staggers in underneath it: the first screen is settled when the curtain lifts.
@MainActor @Observable
final class OpeningCoordinator {
    static let shared = OpeningCoordinator()
    var isVisible = false
}

/// Laydio's mark: a row of rounded bars rising and falling like a level meter, drawn in the accent. Still under Reduce Motion.
struct LaydioWaveMark: View {
    var animated = true
    var bars = 5
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animated)) { context in
            Canvas { ctx, size in
                let t = animated ? context.date.timeIntervalSinceReferenceDate : 0
                let gap = size.width * 0.06
                let w = (size.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
                for i in 0..<bars {
                    // Each bar has its own slow phase, so the row breathes rather than marches.
                    let rest = [0.42, 0.78, 1.0, 0.64, 0.36][i % 5]
                    let swing = animated ? 0.22 * sin(t * (2.1 + Double(i) * 0.37) + Double(i) * 1.3) : 0
                    let h = size.height * CGFloat(min(1, max(0.18, rest + swing)))
                    let rect = CGRect(x: CGFloat(i) * (w + gap), y: (size.height - h) / 2, width: w, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: w / 2), with: .linearGradient(
                        Gradient(colors: [accent, accent.opacity(0.55)]), startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The wordmark: "laydio" in heavy lowercase with the mark before it.
struct LaydioWordmark: View {
    var size: CGFloat = 22
    var animated = false
    var body: some View {
        HStack(spacing: size * 0.32) {
            LaydioWaveMark(animated: animated).frame(width: size * 0.95, height: size * 0.95)
            Text(verbatim: "laydio")
                .font(.system(size: size * 1.08, weight: .bold, design: .serif))
                .tracking(-size * 0.02)
                .foregroundStyle(ColorTokens.textPrimary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Laydio"))
    }
}
