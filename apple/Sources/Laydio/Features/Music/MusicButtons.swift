import SwiftUI

// The Music button system: one set of styles for every button in Music, so a button looks and behaves the same on every page.
//
// Names (stable): `MusicButtonVariant` (primary, secondary, tertiary, destructive, icon, chip, hero), `MusicButtonSize` (compact 28, regular 32,
// large 40), `MusicButtonMetrics`, `MusicButtonLogic`, `MusicButtonStyle`, `View.musicButton(_:size:selected:accentText:)`,
// `ButtonStyle.music(_:)`, `MusicButton`, `MusicIconButton`, `MusicToggleChip`.
//
// Rules: a filled button is the accent with the app's accent-contrast label and no glow or blur shadow; one primary action per section; the corner
// is a capsule for filled, glass and chip buttons and `MusicCorner.control` for the quiet ones; hover, pressed and disabled are visible; the focus ring shows for the keyboard only;
// Increase Contrast adds an outline; Reduce Motion drops the press scale; the hit area is at least `MusicHitTarget.minimum` (28 pt Mac, 44 pt touch).

enum MusicButtonVariant: CaseIterable, Sendable {
    /// The one main action of a section: accent fill.
    case primary
    /// A neutral fill with a hairline edge.
    case secondary
    /// Plain text; the accent shows on hover.
    case tertiary
    /// Removes or clears something: danger-tinted.
    case destructive
    /// A symbol alone, with a hover fill.
    case icon
    /// A filter or toggle chip (capsule).
    case chip
    /// The large play action of a hero header.
    case hero
    /// A symbol alone on a round glass disc: the icon buttons of a page header (heart, add to playlist, share, more).
    case glassIcon
}

enum MusicButtonSize: CaseIterable, Sendable {
    case compact, regular, large

    /// The height scale, from the spacing tokens: 28, 32 and 40 pt.
    var height: CGFloat {
        switch self {
        case .compact: MusicSpace.xl + MusicSpace.xxs
        case .regular: MusicSpace.xxl
        case .large: MusicSpace.huge
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .compact: MusicSpace.sm
        case .regular: MusicSpace.md
        case .large: MusicSpace.lg
        }
    }

    var role: MusicTypeRole { self == .compact ? .secondary : .card }
    var iconSize: CGFloat { self == .large ? MusicIconSize.large : MusicIconSize.medium }
    var corner: CGFloat { self == .large ? MusicCorner.controlLarge : MusicCorner.control }
}

enum MusicButtonState: Equatable, Sendable { case rest, hover, pressed, disabled }

/// Pure sizes: the visible height and the hit area on each platform.
enum MusicButtonMetrics {
    /// The visible height: the scale value, raised to the platform hit-target minimum.
    static func height(_ size: MusicButtonSize, minimum: CGFloat = MusicHitTarget.minimum) -> CGFloat { max(size.height, minimum) }

    /// The side of an icon button: a square at the size's height.
    static func iconSide(_ size: MusicButtonSize, minimum: CGFloat = MusicHitTarget.minimum) -> CGFloat { height(size, minimum: minimum) }

    static func meetsHitTarget(_ size: MusicButtonSize, minimum: CGFloat) -> Bool { height(size, minimum: minimum) >= minimum }

    /// Only the strong accent actions are pills. Everything else (secondary actions, chips, icon buttons, destructive) is quiet: transparent at rest, the small corner, a neutral wash on hover.
    static func usesCapsule(_ variant: MusicButtonVariant) -> Bool {
        switch variant { case .primary, .hero: true; case .secondary, .chip, .glassIcon, .destructive, .tertiary, .icon: false }
    }

    static func corner(_ variant: MusicButtonVariant, size: MusicButtonSize) -> CGFloat { size.corner }
}

/// Pure choices behind the look.
enum MusicButtonLogic {
    static func state(enabled: Bool, pressed: Bool, hovering: Bool) -> MusicButtonState {
        if !enabled { return .disabled }
        if pressed { return .pressed }
        return hovering ? .hover : .rest
    }

    /// Filled variants carry an accent fill.
    static func isFilled(_ variant: MusicButtonVariant, selected: Bool = false) -> Bool {
        switch variant {
        case .primary, .hero: true
        case .chip, .secondary, .tertiary, .destructive, .icon, .glassIcon: false
        }
    }

    /// No variant is glass any more: no blur, no hairline, no lift. The quiet variants show a neutral wash on hover instead.
    static func isGlass(_ variant: MusicButtonVariant) -> Bool { false }

    /// A chosen chip is TONAL, not filled: a tint of the accent, an accent edge and a check (see `MusicChip`), with the label in the normal text colour. A solid accent
    /// block on every chosen chip shouted over the content it filters, and its contrast depended on the accent; the tint keeps the label readable on any theme.
    static func isTonal(_ variant: MusicButtonVariant, selected: Bool) -> Bool { variant == .chip && selected }

    /// The tint of the accent behind a chosen chip, by state.
    static func tonalOpacity(_ state: MusicButtonState) -> Double {
        switch state {
        case .rest: 0.1
        case .hover: 0.14
        case .pressed: 0.2
        case .disabled: 0.06
        }
    }

    /// How much of the accent shows in each state.
    static func fillOpacity(_ state: MusicButtonState) -> Double {
        switch state {
        case .rest: 1
        case .hover: 0.92
        case .pressed: 0.8
        case .disabled: 0.35
        }
    }

    /// The label colour on a filled button: the app's accent-contrast helper.
    static func labelInk(fill: Color) -> Color { MusicContrast.inkOn(fill) }

    /// The keyboard-only focus ring (the shared Music rule: focused, and focus came from the keyboard).
    static func showsFocusRing(focused: Bool, keyboard: Bool) -> Bool { MusicRowMarkerState.showsFocusRing(focused: focused, keyboard: keyboard) }

    /// The press scale; none under Reduce Motion.
    static func pressScale(pressed: Bool, reduceMotion: Bool) -> CGFloat { pressed && !reduceMotion ? 0.97 : 1 }

    /// A small rise on hover for the pills and discs; none under Reduce Motion.
    static func hoverScale(hovering: Bool, enabled: Bool, reduceMotion: Bool) -> CGFloat { hovering && enabled && !reduceMotion ? 1.025 : 1 }
}

struct MusicButtonStyle: ButtonStyle {
    var variant: MusicButtonVariant = .secondary
    var size: MusicButtonSize = .regular
    var selected = false
    /// A secondary button whose text is the accent.
    var accentText = false

    func makeBody(configuration: Configuration) -> some View {
        #if os(iOS)
        MusicButtonTouchSwitch(configuration: configuration, variant: variant, size: size, selected: selected, accentText: accentText)
        #else
        MusicButtonBody(configuration: configuration, variant: variant, size: size, selected: selected, accentText: accentText)
        #endif
    }
}

extension EnvironmentValues {
    /// Set by a settings card on iPhone and iPad: its text buttons draw as grouped-list row buttons (accent text, 44 pt row), not as boxed desktop buttons.
    var musicSettingsRowButtons: Bool { get { self[MusicSettingsRowButtonsKey.self] } set { self[MusicSettingsRowButtonsKey.self] = newValue } }
}

private struct MusicSettingsRowButtonsKey: EnvironmentKey { static let defaultValue = false }

#if os(iOS)
/// Picks the look of a Music button on iPhone and iPad: inside a settings card the text variants become list-row buttons; everything else keeps the Music look.
private struct MusicButtonTouchSwitch: View {
    let configuration: ButtonStyleConfiguration
    let variant: MusicButtonVariant
    let size: MusicButtonSize
    let selected: Bool
    let accentText: Bool
    @Environment(\.musicSettingsRowButtons) private var rows

    var body: some View {
        switch (rows, variant) {
        case (true, .primary), (true, .secondary), (true, .tertiary), (true, .destructive):
            MusicSettingsRowButtonLook(configuration: configuration, destructive: variant == .destructive, strong: variant == .primary)
        default:
            MusicButtonBody(configuration: configuration, variant: variant, size: size, selected: selected, accentText: accentText)
        }
    }
}

/// The grouped-list button of iOS Settings: accent (or danger) text on the row, no plate, dimmed while pressed.
private struct MusicSettingsRowButtonLook: View {
    let configuration: ButtonStyleConfiguration
    let destructive: Bool
    let strong: Bool
    @Environment(\.laydioAccent) private var accent
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        configuration.label
            .font(.body.weight(strong ? .semibold : .regular))
            .foregroundStyle(destructive ? ColorTokens.danger : accent)
            .lineLimit(2).multilineTextAlignment(.leading)
            .frame(minHeight: MusicHitTarget.minimum)
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.5 : 1)
    }
}
#endif

extension ButtonStyle where Self == MusicButtonStyle {
    static func music(_ variant: MusicButtonVariant = .secondary, size: MusicButtonSize = .regular, selected: Bool = false, accentText: Bool = false) -> MusicButtonStyle {
        MusicButtonStyle(variant: variant, size: size, selected: selected, accentText: accentText)
    }
}

extension View {
    /// The Music button look: `Button("Play") { }.musicButton(.primary)`. Also turns off the system focus effect; the style draws its own keyboard ring.
    func musicButton(_ variant: MusicButtonVariant = .secondary, size: MusicButtonSize = .regular, selected: Bool = false, accentText: Bool = false) -> some View {
        buttonStyle(MusicButtonStyle(variant: variant, size: size, selected: selected, accentText: accentText)).focusEffectDisabled()
    }
}

private struct MusicButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let variant: MusicButtonVariant
    let size: MusicButtonSize
    let selected: Bool
    let accentText: Bool
    @Environment(\.laydioAccent) private var accent
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var hovering = false
    @State private var keyboard = false

    private var reduce: Bool { BrandMotion.reduced(systemReduceMotion) }
    private var state: MusicButtonState { MusicButtonLogic.state(enabled: enabled, pressed: configuration.isPressed, hovering: hovering) }
    private var filled: Bool { MusicButtonLogic.isFilled(variant, selected: selected) }
    private var tonal: Bool { MusicButtonLogic.isTonal(variant, selected: selected) }
    private var height: CGFloat { MusicButtonMetrics.height(size) }
    /// The lit top edge belongs to the desktop plates; on touch the tones are flat.
    private var desktopPlates: Bool { #if os(iOS)
        false
        #else
        true
        #endif
    }

    private var shape: RoundedRectangle {
        // Forge: machined corners for every variant; the icon buttons are firm squares.
        RoundedRectangle(cornerRadius: variant == .glassIcon ? LaydioShape.iconCorner : MusicCorner.control, style: .continuous)
    }

    /// The glow of a filled button and the lift of a glass one. Both are theme colours (the accent, the app background), never fixed black or white.
    private var shadow: (color: Color, radius: CGFloat, y: CGFloat) {
        guard state != .disabled else { return (.clear, 0, 0) }
        return (.clear, 0, 0)
    }

    private var fill: Color {
        // Forge: the one main action is a solid plate of the theme's accent; secondary actions, chips and icon buttons are gunmetal plates.
        if filled { return accent.opacity(MusicButtonLogic.fillOpacity(state)) }
        if tonal { return accent.opacity(MusicButtonLogic.tonalOpacity(state) + 0.06) }
        switch variant {
        case .destructive: return state == .hover ? ColorTokens.danger.opacity(0.12) : state == .pressed ? ColorTokens.danger.opacity(0.18) : .clear
        #if os(iOS)
        // touch: a secondary action is a soft tone, a chip is a soft capsule (white 8%) until chosen, a glass icon keeps its scrim; none has an outline
        case .secondary: return state == .disabled ? ColorTokens.elevated.opacity(0.3) : ColorTokens.elevated.opacity(0.7)
        case .chip: return Color.white.opacity(state == .pressed ? 0.16 : 0.08)
        case .glassIcon: return state == .disabled ? ColorTokens.elevated.opacity(0.5) : ColorTokens.elevated
        #else
        case .secondary, .chip, .glassIcon: return state == .disabled ? ColorTokens.elevated.opacity(0.5) : ColorTokens.elevated
        #endif
        case .tertiary, .icon, .primary, .hero: return .clear
        }
    }

    /// A quiet wash over neutral fills while hovered or pressed.
    private var wash: Color {
        guard variant == .secondary || variant == .icon || variant == .chip || variant == .glassIcon, !filled else { return .clear }
        switch state { case .hover: return ColorTokens.line; case .pressed: return ColorTokens.lineStrong; default: return .clear }
    }

    private var ink: Color {
        let base: Color
        if filled { base = ColorTokens.onAccent(accent) }
        else {
            switch variant {
            case .destructive: base = ColorTokens.danger
            case .tertiary: base = state == .hover || state == .pressed ? ColorTokens.textPrimary : ColorTokens.textSecondary
            case .icon: base = state == .hover || state == .pressed ? ColorTokens.textPrimary : ColorTokens.textSecondary
            case .secondary: base = ColorTokens.textPrimary
            case .glassIcon: base = state == .hover || state == .pressed ? ColorTokens.textPrimary : ColorTokens.textPrimary.opacity(0.88)
            // A chip at rest is quiet text that comes up on hover; a chosen one is the full text colour (its accent is the tint, the edge and the check).
            case .chip: base = tonal || state == .hover || state == .pressed ? ColorTokens.textPrimary : ColorTokens.textSecondary
            case .primary, .hero: base = ColorTokens.textPrimary
            }
        }
        return state == .disabled ? base.opacity(0.5) : base
    }

    /// The machined edge: a crisp hairline round the gunmetal plates, the accent round a chosen chip.
    private var edge: Color? {
        #if os(iOS)
        return nil
        #else
        guard !filled else { return nil }
        switch variant {
        case .chip: return tonal ? accent.opacity(0.85) : ColorTokens.lineStrong
        case .secondary, .glassIcon: return ColorTokens.lineStrong
        default: return nil
        }
        #endif
    }

    var body: some View {
        configuration.label
            .font(variant == .icon || variant == .glassIcon ? Font.system(size: size.iconSize, weight: .semibold) : size.role.font)
            .fontWeight(filled ? (desktopPlates ? .heavy : .semibold) : (variant == .secondary || variant == .chip ? .semibold : nil))
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, variant == .icon || variant == .glassIcon ? 0 : size.horizontalPadding + (variant == .hero || variant == .primary ? MusicSpace.xxs : 0))
            // A chip is never a sliver: even "All" is wide enough to hit (and the hit area is the whole capsule).
            .frame(minWidth: variant == .icon || variant == .glassIcon ? MusicButtonMetrics.iconSide(size) : (variant == .chip ? MusicSpace.huge : nil), minHeight: height)
            .background {
                ZStack {
                    // Glass: a blur of what is behind, under the tinted fill.
                    if MusicButtonLogic.isGlass(variant) { shape.fill(MusicInk.scrim(.medium)) }
                    shape.fill(fill)
                }
            }
            .overlay { shape.fill(wash).allowsHitTesting(false) }
            #if os(iOS)
            // Touch: the main action is lit softly from above, a gradient inside the plate, never an outline or a glow.
            .overlay {
                if filled, state != .disabled {
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.18), .clear, Color.black.opacity(0.10)], startPoint: .top, endPoint: .bottom)).allowsHitTesting(false)
                }
            }
            #endif
            .shadow(color: shadow.color, radius: shadow.radius, y: shadow.y)
            .overlay { if let edge, !MusicButtonLogic.isGlass(variant) { shape.strokeBorder(edge, lineWidth: 1).allowsHitTesting(false) } }
            // Lit from above: a faint bright top edge on every plate, the theme's own strength.
            .overlay {
                if desktopPlates, filled || variant == .secondary || variant == .chip || variant == .glassIcon {
                    shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(ColorTokens.highlight * (filled ? 3 : 1.5)), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .musicContrastBorder(cornerRadius: size.corner, always: false)
            .overlay {
                if MusicButtonLogic.showsFocusRing(focused: focused, keyboard: keyboard) {
                    shape.strokeBorder(filled ? ColorTokens.textPrimary : accent, lineWidth: 2).padding(-MusicSpace.xxs / 2).allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .scaleEffect(MusicButtonLogic.pressScale(pressed: configuration.isPressed, reduceMotion: reduce) * (filled || MusicButtonLogic.isGlass(variant) ? MusicButtonLogic.hoverScale(hovering: hovering, enabled: enabled, reduceMotion: reduce) : 1))
            .animation(MusicMotion.animation(.press, reduce: reduce), value: configuration.isPressed)
            .animation(MusicMotion.animation(.hover, reduce: reduce), value: hovering)
            .onChange(of: configuration.isPressed) { _, down in
                if down { PremiumFeedback.tick() }
                #if os(iOS)
                if down, filled, !reduce { UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.7) }
                #endif
            }
            .onHover { hovering = $0 }
            .onChange(of: focused) { _, now in keyboard = now && !hovering }
    }
}

// MARK: - Views

/// atlas: the caller passes the Atlas id of the control in `atlas`, and it is applied to the button here.
/// A text button with an optional leading symbol and a spinner while `busy`.
struct MusicButton: View {
    let title: String
    var systemImage: String?
    var variant: MusicButtonVariant = .secondary
    var size: MusicButtonSize = .regular
    var busy = false
    var role: ButtonRole?
    var atlas: String?
    var accessibilityLabel: String?
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            HStack(spacing: MusicSpace.xs) {
                if busy { ProgressView().controlSize(.small) }
                else if let systemImage { Image(systemName: systemImage).font(.system(size: size.iconSize, weight: .semibold)).accessibilityHidden(true) }
                Text(title.loc)
            }
        }
        .musicButton(variant, size: size)
        .accessibilityLabel(Text((accessibilityLabel ?? title).loc))
        .atlasOptional(atlas)
    }
}

/// atlas: the caller passes the Atlas id of the control in `atlas`, and it is applied to the button here.
/// A symbol-only button with a tooltip and a spoken label (both the same words).
struct MusicIconButton: View {
    let systemImage: String
    let label: String
    var size: MusicButtonSize = .compact
    var atlas: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: systemImage).accessibilityHidden(true) }
            .musicButton(.icon, size: size)
            .accessibilityLabel(Text(label.loc)).help(Text(label.loc))
            .atlasOptional(atlas)
    }
}

/// atlas: the caller passes the Atlas id of the control in `atlas`, and it is applied to the chip here.
/// A filter or toggle chip. A selected chip is filled and also shows a check, so state never rests on colour alone.
struct MusicToggleChip: View {
    let title: String
    @Binding var isOn: Bool
    var atlas: String?

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: MusicSpace.xxs) {
                if isOn { Image(systemName: "checkmark").font(.system(size: MusicIconSize.small, weight: .bold)).accessibilityHidden(true) }
                Text(title.loc)
            }
        }
        .musicButton(.chip, size: .compact, selected: isOn)
        .accessibilityLabel(Text(title.loc)).accessibilityValue(Text(isOn ? "On" : "Off")).accessibilityAddTraits(isOn ? .isSelected : [])
        .atlasOptional(atlas)
    }
}
