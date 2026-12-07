import SwiftUI
import Observation
#if os(macOS)
import AppKit
#endif

/// The colours of what is playing, lifted from its artwork, that light Laydio's black stage. Music sets them when the song changes;
/// the backdrop fades between them slowly, like stage lighting.
@MainActor @Observable
final class LaydioAmbient {
    static let shared = LaydioAmbient()
    /// Two or three colours from the cover, strongest first. Empty: the stage rests on the accent's own glow.
    var colors: [Color] = []
    /// 0 (dark stage) ... 1 (full light). Lowered while a list is being read, raised in the hero and the full player.
    var intensity: Double = 1
}

/// The window's backdrop: a near-black stage with two soft pools of light from the music (or the accent when nothing plays),
/// a faint vertical fall-off and grain-free vignette. It never moves under the pointer and never animates faster than a scene change.
struct ThemeBackdrop: View {
    @State private var ambient = LaydioAmbient.shared
    @Environment(\.laydioAccent) private var accent
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        // Editorial restraint: only the artwork lights the stage. With nothing playing it is plain black, not an accent glow.
        let lights = ambient.colors
        let k = reduceTransparency || lights.isEmpty ? 0 : ambient.intensity
        ZStack {
            ColorTokens.background
            // A theme with a lit stage: three colours corner to corner and two soft glows (the glossy, classic and colour themes). Forge and the other flat themes skip this.
            let lit = ThemeStore.palette
            if lit.backdrop.count >= 3 {
                LinearGradient(colors: lit.backdrop.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
                if lit.glows.count >= 2 {
                    RadialGradient(colors: [Color(hex: lit.glows[0]).opacity(0.42), .clear], center: UnitPoint(x: 0.1, y: 0.02), startRadius: 0, endRadius: 560)
                    RadialGradient(colors: [Color(hex: lit.glows[1]).opacity(0.30), .clear], center: UnitPoint(x: 0.95, y: 0.7), startRadius: 0, endRadius: 620)
                }
            }
            // Forge: cold steel overhead, a faint gunmetal light falling from the top edge onto the carbon stage.
            LinearGradient(colors: [ColorTokens.elevated.opacity(0.55), ColorTokens.background.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.32))
            if !lights.isEmpty {
                RadialGradient(colors: [lights[0].opacity(0.17 * k), .clear], center: UnitPoint(x: 0.22, y: -0.08), startRadius: 0, endRadius: 820)
                RadialGradient(colors: [(lights.count > 1 ? lights[1] : lights[0]).opacity(0.09 * k), .clear], center: UnitPoint(x: 0.98, y: 0.3), startRadius: 0, endRadius: 760)
            }
            // The fall-off toward the floor of the stage, and a vignette that keeps the corners black.
            LinearGradient(colors: [.clear, ColorTokens.background.opacity(0.65)], startPoint: UnitPoint(x: 0.5, y: 0.25), endPoint: .bottom)
            RadialGradient(colors: [.clear, Color.black.opacity(0.55)], center: .center, startRadius: 380, endRadius: 1400)
        }
        .animation(AnimationTokens.scene, value: ambient.colors.count)
        .drawingGroup()
    }
}

/// Smoked-black glass for chrome (the rail, menus, dialogs, the player). Solid under Reduce Transparency.
struct GlassBackground: View {
    var radius: CGFloat = 0
    var edge = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            // Flat ink, not frosted glass: chrome is a solid near-black plate with a hairline edge.
            shape.fill(reduceTransparency ? ColorTokens.elevated : ColorTokens.glassFill)
        }
        .overlay { if edge { shape.strokeBorder(ColorTokens.line, lineWidth: 1) } }
    }
}

extension View {
    func glass(radius: CGFloat = 0, edge: Bool = true) -> some View { background(GlassBackground(radius: radius, edge: edge)) }
}

/// A quiet content surface: smoked glass over the stage with a hairline.
struct SurfaceStyle: ViewModifier {
    var radius: CGFloat = LayoutTokens.radiusPanel
    var fill: Color = ColorTokens.surface
    func body(content: Content) -> some View {
        content
            .background { SurfaceBackground(radius: radius, fill: fill) }
            .desktopOutline { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(ColorTokens.line) }
    }
}

extension View {
    func surface(radius: CGFloat = LayoutTokens.radiusPanel, fill: Color = ColorTokens.surface) -> some View { modifier(SurfaceStyle(radius: radius, fill: fill)) }
}

/// Fill for a panel or card: frosted and tinted so the stage's light shows through.
struct SurfaceBackground: View {
    var radius: CGFloat
    var fill: Color
    var body: some View {
        // Flat ink: an opaque plate keeps text crisp and costs nothing to draw (no live blur under scrolling content).
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill)
    }
}

/// Apple's Liquid Glass on macOS 26 and later; a frosted material on earlier systems.
struct NativeGlass<S: Shape>: View {
    let shape: S
    var tint: Color = .clear
    var body: some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            Color.clear.glassEffect(tint == .clear ? .regular : .regular.tint(tint), in: shape)
        } else {
            shape.fill(.ultraThinMaterial).overlay(shape.fill(tint))
        }
    }
}

/// The top-lit sheen on chrome and panels, with a bright hairline along the top edge.
struct GlossSheen: View {
    var cornerRadius: CGFloat = 0
    var streak = true

    var body: some View {
        let sheen = ColorTokens.sheen, edge = ColorTokens.highlight
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        // Editorial: no gloss or specular streak, only the faint hairline of light along the top edge.
        ZStack {
            if sheen > 0 { shape.fill(LinearGradient(colors: [Color.white.opacity(sheen), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55))) }
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(edge), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.25)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

/// Hover and press for a plain control: a soft wash under the pointer, a deeper one while held with a small settle, and a light trackpad tap.
struct HoverHighlight: ViewModifier {
    @State private var hovering = false
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var systemReduce
    var radius: CGFloat = LayoutTokens.radiusSmall
    private var reduce: Bool { BrandMotion.reduced(systemReduce) }

    func body(content: Content) -> some View {
        content
            .background(Color.white.opacity(pressed ? 0.09 : (hovering ? 0.045 : 0)), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            #if os(macOS)
            .scaleEffect(pressed && !reduce ? 0.985 : 1)
            .animation(pressed ? AnimationTokens.quick : .spring(response: 0.3, dampingFraction: 0.7), value: pressed)
            #endif
            .animation(AnimationTokens.quick, value: hovering)
            .onHover { hovering = $0 }
            #if os(macOS)
            ._onButtonGesture(pressing: { down in
                guard down != pressed else { return }
                pressed = down
                if down { PremiumFeedback.tick() }
            }, perform: {})
            #endif
    }
}

extension View {
    func hoverHighlight(radius: CGFloat = LayoutTokens.radiusSmall) -> some View { modifier(HoverHighlight(radius: radius)) }
}

/// The tactile half of a click: one light trackpad tap, at most one per 70 ms, silent under Reduce Motion.
@MainActor
enum PremiumFeedback {
    private static var last = Date.distantPast

    static func tick() {
        #if os(macOS)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !UserDefaults.app.bool(forKey: DefaultsKey.reduceMotion) else { return }
        let now = Date()
        guard now.timeIntervalSince(last) > 0.07 else { return }
        last = now
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        #endif
    }
}

/// Applies Laydio's look to everything below it: the dark stage, the accent, the base font and hidden scroll indicators.
struct LaydioThemeModifier: ViewModifier {
    let settings: AppSettings
    func body(content: Content) -> some View {
        content
            .environment(\.laydioAccent, settings.theme.accent)
            .environment(\.laydioDensity, settings.density)
            .transaction { t in if settings.reduceMotion { t.disablesAnimations = true; t.animation = nil } }
            .tint(settings.theme.accent)
            .preferredColorScheme(.dark)
            .font(Typography.body)
            .foregroundStyle(ColorTokens.textPrimary)
            .scrollIndicators(.hidden)
            .defaultAppStorage(.app)
    }
}

extension View {
    func laydioTheme(_ settings: AppSettings) -> some View { modifier(LaydioThemeModifier(settings: settings)) }
}

extension View {
    /// An outline round a plate or card. The desktop draws it; iPhone and iPad separate surfaces by tone and spacing instead, so nothing there is boxed in.
    @ViewBuilder func desktopOutline<O: View>(@ViewBuilder _ outline: () -> O) -> some View {
        #if os(iOS)
        self
        #else
        self.overlay(outline())
        #endif
    }
}

/// A rule between rows or sections: the system divider on every platform.
struct LaydioDivider: View {
    var body: some View { Divider() }
}
