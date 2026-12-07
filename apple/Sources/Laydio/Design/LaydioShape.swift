import SwiftUI

/// Laydio's shapes. Controls are machined, not pills: a rounded rectangle with a firm corner. Artist photos and avatars stay round.
enum LaydioShape {
    /// The corner of chips, segments, buttons and bars.
    static let corner: CGFloat = 8
    /// The corner of the square icon buttons (44 pt): firm, still clearly a button.
    static let iconCorner: CGFloat = 12
}

/// The control shape: a rounded rectangle at `LaydioShape.corner`, never rounder than a capsule, so a thin bar (a progress track, a grabber)
/// keeps its rounded ends and a chip or a button gets the firm corner.
struct LaydioCapsule: InsettableShape {
    var corner: CGFloat = LaydioShape.corner
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        guard r.width > 0, r.height > 0 else { return Path() }
        return Path(roundedRect: r, cornerRadius: min(corner, min(r.width, r.height) / 2), style: .continuous)
    }

    func inset(by amount: CGFloat) -> LaydioCapsule { var s = self; s.inset += amount; return s }
}

/// The icon-button shape (round header and toolbar buttons): a firm square.
struct LaydioIconShape: InsettableShape {
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path { LaydioCapsule(corner: LaydioShape.iconCorner, inset: inset).path(in: rect) }
    func inset(by amount: CGFloat) -> LaydioIconShape { var s = self; s.inset += amount; return s }
}
