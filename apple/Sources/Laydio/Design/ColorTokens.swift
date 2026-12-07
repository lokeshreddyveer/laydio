import SwiftUI

/// Semantic colour tokens. Raw values live in `ThemePalette`; screens read these and never carry a colour of their own.
enum ColorTokens {
    private static var p: ThemePalette { ThemeStore.palette }
    static var background: Color { Color(hex: p.background) }
    static var panel: Color { Color(hex: p.panel) }
    static var sidebar: Color { panel }
    static var surface: Color { Color(hex: p.surface) }
    static var card: Color { Color(hex: p.card) }
    static var elevated: Color { Color(hex: p.elevated) }
    static var accentDefault: Color { Color(hex: p.accent) }
    /// The accent in force: the person's choice in Settings, kept visible on the black stage.
    static var accent: Color { ThemeStore.state.userAccent.map { visibleAccent($0, onSurfaces: [p.background, p.surface, p.card]) } ?? accentDefault }
    /// Text that acts (a link, "Show all"): editorial monochrome, bright white. The accent is kept for rules, marks and the one playing row.
    static var accentText: Color { Color(hex: p.text, opacity: 0.86) }
    static var live: Color { Color(hex: p.live) }
    static var barFill: Color { Color(hex: p.bar) }
    static var glassFill: Color { Color(hex: p.glass) }

    static var textPrimary: Color { Color(hex: p.text) }
    private static var contrast: Bool { ThemeStore.state.highContrast }
    static var textSecondary: Color { contrast ? Color(hex: p.text, opacity: 0.9) : Color(hex: p.textSecondary) }
    static var textTertiary: Color { contrast ? Color(hex: p.text, opacity: 0.75) : Color(hex: p.textTertiary) }

    static var line: Color { Color.white.opacity(contrast ? 0.35 : 0.07) }
    static var border: Color { line }
    static var lineStrong: Color { Color.white.opacity(contrast ? 0.55 : 0.16) }
    static var borderStrong: Color { lineStrong }
    static let starRating = Color(hex: 0xFFC53D)
    static let glassEdge = Color(hex: 0xFFFFFF, opacity: 0.12)

    static var glassy: Bool { p.glassy }
    static var nativeGlass: Bool { p.nativeGlass && !ThemeStore.state.frostedOnly }
    static var contentBackground: Color { p.glassy ? .clear : Color(hex: p.background) }
    static var sheen: Double { p.sheen }
    static var highlight: Double { p.highlight }

    static let success = Color(hex: 0x34D399)
    static let warning = Color(hex: 0xFBBF24)
    static let danger = Color(hex: 0xFF4D4F)
}

extension ColorTokens {
    /// An accent the person picked, kept visible: under `minimum` contrast against the lightest surface it is lightened toward white until it passes, and not a step more.
    static func visibleAccent(_ color: Color, onSurfaces surfaces: [UInt32], minimum: Double = 3) -> Color {
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func lum(_ h: UInt32) -> Double { 0.2126 * lin(Double((h >> 16) & 255) / 255) + 0.7152 * lin(Double((h >> 8) & 255) / 255) + 0.0722 * lin(Double(h & 255) / 255) }
        let bg = surfaces.map(lum).max() ?? 0
        let r = color.resolve(in: EnvironmentValues())
        let (cr, cg, cb) = (Double(r.red), Double(r.green), Double(r.blue))
        func ratio(_ t: Double) -> Double {
            let (a, b, c) = (cr + (1 - cr) * t, cg + (1 - cg) * t, cb + (1 - cb) * t)
            let l = 0.2126 * lin(a) + 0.7152 * lin(b) + 0.0722 * lin(c)
            return (max(l, bg) + 0.05) / (min(l, bg) + 0.05)
        }
        guard ratio(0) < minimum else { return color }
        var t = 0.0
        while t < 1, ratio(t) < minimum + 0.05 { t += 0.02 }
        return Color(.sRGB, red: cr + (1 - cr) * t, green: cg + (1 - cg) * t, blue: cb + (1 - cb) * t, opacity: Double(r.opacity))
    }

    /// Relative luminance (WCAG) of a colour, 0 for black to 1 for white.
    static func luminance(of color: Color) -> Double {
        let r = color.resolve(in: EnvironmentValues())
        return 0.2126 * Double(r.linearRed) + 0.7152 * Double(r.linearGreen) + 0.0722 * Double(r.linearBlue)
    }
    /// The label colour on a solid accent fill: near-black on light accents, white on dark ones.
    static func onAccent(_ accent: Color) -> Color { luminance(of: accent) > 0.18 ? Color(hex: 0x050506) : .white }
}

private struct OnAccentLabel: ViewModifier {
    @Environment(\.laydioAccent) private var accent
    func body(content: Content) -> some View { content.foregroundStyle(ColorTokens.onAccent(accent)) }
}
extension View {
    /// Text or an icon on a solid accent fill: legible on every accent, light or dark.
    func onAccentLabel() -> some View { modifier(OnAccentLabel()) }
}

private struct DensityKey: EnvironmentKey { static let defaultValue = LayoutDensity.compact }
private struct AccentKey: EnvironmentKey { static var defaultValue: Color { ColorTokens.accentDefault } }
extension EnvironmentValues {
    var laydioAccent: Color { get { self[AccentKey.self] } set { self[AccentKey.self] = newValue } }
    var laydioDensity: LayoutDensity { get { self[DensityKey.self] } set { self[DensityKey.self] = newValue } }
}

/// How tightly lists and grids are packed.
enum LayoutDensity: String, CaseIterable, Identifiable {
    case comfortable = "Comfortable", compact = "Compact", extraCompact = "Extra Compact"
    var id: String { rawValue }
    var posterRange: (min: CGFloat, max: CGFloat) {
        switch self { case .comfortable: (150, 200); case .compact: (128, 168); case .extraCompact: (108, 140) }
    }
    var sidebarRowHeight: CGFloat { switch self { case .comfortable: 30; case .compact: 27; case .extraCompact: 24 } }
}
