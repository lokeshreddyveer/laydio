import Foundation
import CoreGraphics

/// The rules every swipe in the touch app shares, so a flick on the mini player, the cover and the page edge all feel the same. Pure values: the views feed
/// them the drag and draw what they answer.
enum LaydioSwipe {
    enum Axis: Equatable { case horizontal, vertical }

    /// The least a finger must travel before it is a swipe at all (below this a tap or a scroll keeps the touch).
    static let slop: CGFloat = 8

    /// Which way the swipe goes, decided once it has travelled `slop` and then kept: a clear lean (1.3 to 1) wins, so a diagonal wobble never moves a page sideways.
    static func axis(dx: CGFloat, dy: CGFloat) -> Axis? {
        let ax = abs(dx), ay = abs(dy)
        guard max(ax, ay) >= slop else { return nil }
        if ax >= ay * 1.3 { return .horizontal }
        if ay >= ax * 1.3 { return .vertical }
        return nil
    }

    /// How far the thing under the finger moves: one to one at first, then more and more reluctantly towards `limit` (a rubber band), so it never leaves the screen
    /// and always feels attached. The sign is kept.
    static func follow(_ t: CGFloat, limit: CGFloat) -> CGFloat {
        guard limit > 0 else { return 0 }
        let a = abs(t)
        let eased = a <= limit * 0.5 ? a : limit * 0.5 + (limit * 0.5) * (1 - 1 / (((a - limit * 0.5) / limit) * 1.2 + 1))
        return t < 0 ? -eased : eased
    }

    /// The distance at which a swipe is meant: a fifth of the width it can travel across, never under 56 points.
    static func threshold(width: CGFloat) -> CGFloat { max(56, width * 0.2) }

    /// Whether the swipe is done on release. Far enough, or a flick: a quick short swipe counts (the finger's predicted landing is far) as long as it has really started.
    static func commits(translation t: CGFloat, predicted p: CGFloat, width: CGFloat) -> Bool {
        let far = abs(t) >= threshold(width: width)
        let flick = abs(t) >= 24 && abs(p) >= max(140, width * 0.5) && (t < 0) == (p < 0)
        return far || flick
    }

    /// True while the finger is past the point where letting go would commit (the view gives a tick of haptics when this turns true).
    static func armed(translation t: CGFloat, width: CGFloat) -> Bool { abs(t) >= threshold(width: width) }

    /// A swipe up that opens a bigger view (the mini player to Now Playing): mostly vertical, up, and far or flicked.
    static func opensUp(dx: CGFloat, dy: CGFloat, predictedDY: CGFloat) -> Bool {
        guard dy < 0, axis(dx: dx, dy: dy) == .vertical else { return false }
        return dy <= -40 || (dy <= -16 && predictedDY <= -120)
    }

    /// Back from the leading edge: the page follows the finger, and lets go for Back when a third across or flung.
    static func goesBack(dx: CGFloat, dy: CGFloat, predictedDX: CGFloat, width: CGFloat) -> Bool {
        guard dx > 0, abs(dy) < max(60, dx * 0.8) else { return false }
        return dx >= max(70, width * 0.33) || (dx >= 24 && predictedDX >= max(180, width * 0.45))
    }
}
