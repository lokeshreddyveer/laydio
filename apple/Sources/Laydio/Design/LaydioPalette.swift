import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// Laydio's themes: one dark stage each, every ground, ink and accent chosen together. Obsidian is the default.
/// The stored value of an earlier accent choice (Ember, Aurora…) reads as Obsidian.
enum LaydioTheme: String, CaseIterable, Identifiable, Sendable {
    // Laydio's own
    case forge, tungsten, blackout, field
    // Black and glossy
    case piano, obsidian, onyx, neon, crimson
    // Classics: the palettes of well-loved dark themes, adapted for music
    case midnight, dracula, nord, mocha, rosePine, everforest, kanagawa, synthwave, materialOcean
    // Colour
    case forest, amethyst, deepOcean, rose, amber

    var id: String { rawValue }

    /// How the theme picker groups the list.
    enum Group: String, CaseIterable, Sendable { case laydio = "Laydio", black = "Black and glossy", classic = "Classics", colour = "Colour" }

    private struct Def { let title: String; let summary: String; let group: Group }
    private var def: Def {
        switch self {
        case .forge: Def(title: "Forge", summary: "Carbon and gunmetal, molten orange", group: .laydio)
        case .tungsten: Def(title: "Tungsten", summary: "Steel, ice blue", group: .laydio)
        case .blackout: Def(title: "Blackout", summary: "Black and white, red only for live", group: .laydio)
        case .field: Def(title: "Field", summary: "Charcoal, olive and sand", group: .laydio)
        case .piano: Def(title: "Piano Black", summary: "True black, mirror gloss, cool blue", group: .black)
        case .obsidian: Def(title: "Obsidian", summary: "Smoked black, cyan", group: .black)
        case .onyx: Def(title: "Onyx", summary: "Deep black, a red pulse", group: .black)
        case .neon: Def(title: "Neon", summary: "Near black with a cyan glow", group: .black)
        case .crimson: Def(title: "Crimson", summary: "Black with a deep red", group: .black)
        case .midnight: Def(title: "Midnight", summary: "Blue-violet night, after Tokyo Night", group: .classic)
        case .dracula: Def(title: "Dracula", summary: "Dark purple, after Dracula", group: .classic)
        case .nord: Def(title: "Nord", summary: "Cool arctic blue-grey, after Nord", group: .classic)
        case .mocha: Def(title: "Mocha", summary: "Soft lavender, after Catppuccin Mocha", group: .classic)
        case .rosePine: Def(title: "Rosé Pine", summary: "Muted rose and iris, after Rosé Pine", group: .classic)
        case .everforest: Def(title: "Everforest", summary: "Forest green and warm grey, after Everforest", group: .classic)
        case .kanagawa: Def(title: "Kanagawa", summary: "Ink blue woodblock tones, after Kanagawa", group: .classic)
        case .synthwave: Def(title: "Synthwave", summary: "Retro purple, hot pink, after Synthwave ’84", group: .classic)
        case .materialOcean: Def(title: "Material Ocean", summary: "Deep ocean blue, after Material Ocean", group: .classic)
        case .forest: Def(title: "Forest Night", summary: "Black-green with a mint accent", group: .colour)
        case .amethyst: Def(title: "Amethyst", summary: "Purple-black, violet", group: .colour)
        case .deepOcean: Def(title: "Deep Ocean", summary: "Dark teal, aqua", group: .colour)
        case .rose: Def(title: "Rose", summary: "Plum-black, rose pink", group: .colour)
        case .amber: Def(title: "Amber Night", summary: "Warm brown-black, amber", group: .colour)
        }
    }
    var title: String { def.title }
    /// One line for the picker.
    var summary: String { def.summary }
    var group: Group { def.group }
    init(stored: String?) { self = stored.flatMap(LaydioTheme.init(rawValue:)) ?? .obsidian }
    var accent: Color { Color(hex: palette.accent) }

    /// A palette from the fields every theme sets; `live` is the accent, the bar and glass are the panel, unless given.
    private static func make(_ bg: UInt32, _ panel: UInt32, _ card: UInt32, _ elevated: UInt32, accent: UInt32, text: UInt32, _ secondary: UInt32, _ tertiary: UInt32,
                             bar: UInt32? = nil, glass: UInt32? = nil, live: UInt32? = nil, highlight: Double = 0.08, sheen: Double = 0,
                             backdrop: [UInt32] = [], glows: [UInt32] = []) -> ThemePalette {
        ThemePalette(background: bg, panel: panel, surface: panel, card: card, elevated: elevated, accent: accent, live: live ?? accent, text: text,
                     textSecondary: secondary, textTertiary: tertiary, bar: bar ?? panel, glass: glass ?? card, highlight: highlight, sheen: sheen,
                     backdrop: backdrop, glows: glows)
    }

    var palette: ThemePalette {
        switch self {
        case .forge:
            ThemePalette(background: 0x0A0A0B, panel: 0x121315, surface: 0x121315, card: 0x16171A, elevated: 0x1E2024, accent: 0xFF6A1A,
                         live: 0xFF6A1A, text: 0xF2EFEA, textSecondary: 0xA39F98, textTertiary: 0x6F6B65, bar: 0x121315, glass: 0x18191C, highlight: 0.08)
        case .tungsten:
            ThemePalette(background: 0x090B0E, panel: 0x11151A, surface: 0x11151A, card: 0x161B21, elevated: 0x1E252D, accent: 0x3FA9FF,
                         live: 0x3FA9FF, text: 0xEDF2F7, textSecondary: 0x9BA6B2, textTertiary: 0x65707C, bar: 0x11151A, glass: 0x161B21, highlight: 0.08)
        case .blackout:
            ThemePalette(background: 0x000000, panel: 0x0B0B0B, surface: 0x0B0B0B, card: 0x121212, elevated: 0x1C1C1C, accent: 0xFFFFFF,
                         live: 0xFF3030, text: 0xFFFFFF, textSecondary: 0xA6A6A6, textTertiary: 0x6C6C6C, bar: 0x0B0B0B, glass: 0x141414, highlight: 0.1)
        case .field:
            ThemePalette(background: 0x0D0E0B, panel: 0x141511, surface: 0x141511, card: 0x1A1C16, elevated: 0x24261E, accent: 0xB5C432,
                         live: 0xB5C432, text: 0xEDE6D6, textSecondary: 0xB0A78F, textTertiary: 0x787162, bar: 0x141511, glass: 0x1A1C16, highlight: 0.08)
        case .piano:
            Self.make(0x000000, 0x050507, 0x0C0C10, 0x15151B, accent: 0x4DA3FF, text: 0xFAFAFC, 0xA9ABB5, 0x70727D, bar: 0x000000, glass: 0x08080B, highlight: 0.2, sheen: 0.06,
                      backdrop: [0x14141C, 0x050507, 0x000000], glows: [0x2A3A66, 0x3A2A55])
        case .obsidian:
            Self.make(0x0B0D12, 0x11141B, 0x151922, 0x1B202A, accent: 0x2BB8F0, text: 0xF5F6F8, 0xA2A7B2, 0x77808E, bar: 0x07090C, glass: 0x0F1218,
                      backdrop: [0x131A24, 0x0B0D12, 0x090B10], glows: [0x0E4A63, 0x23304A])
        case .onyx:
            Self.make(0x040405, 0x09090B, 0x101013, 0x18181D, accent: 0xFF4D5A, text: 0xF7F7F8, 0xA6A6AF, 0x76767F, bar: 0x000000, glass: 0x0A0A0D, highlight: 0.18, sheen: 0.05,
                      backdrop: [0x14090B, 0x040405, 0x000000], glows: [0x5A1219, 0x1A1A24])
        case .neon:
            Self.make(0x05070A, 0x0A0E13, 0x0F151C, 0x172029, accent: 0x22E6F2, text: 0xF1FBFC, 0x9FB6BC, 0x66808A, bar: 0x04060A, glass: 0x0C1218,
                      backdrop: [0x061C22, 0x05070A, 0x0A0615], glows: [0x0A4F5C, 0x3A0A5C])
        case .crimson:
            Self.make(0x0A0506, 0x120A0C, 0x1A0F12, 0x25161A, accent: 0xE5334B, text: 0xFBF2F3, 0xB8A3A7, 0x7F6A6E, glass: 0x160C0F,
                      backdrop: [0x240A10, 0x0A0506, 0x050303], glows: [0x6A1424, 0x2A0A18])
        case .midnight:
            Self.make(0x16161E, 0x1A1B26, 0x20212E, 0x292E42, accent: 0x7AA2F7, text: 0xC0CAF5, 0x9AA5CE, 0x6A74A0,
                      backdrop: [0x1F2335, 0x16161E, 0x12121A], glows: [0x2A3A78, 0x3A2A6A])
        case .dracula:
            Self.make(0x191A21, 0x21222C, 0x282A36, 0x343746, accent: 0xBD93F9, text: 0xF8F8F2, 0xB9BBD0, 0x7A82A8,
                      backdrop: [0x262838, 0x191A21, 0x14151B], glows: [0x4A2F7A, 0x7A2F5A])
        case .nord:
            Self.make(0x242933, 0x2B303B, 0x2E3440, 0x3B4252, accent: 0x88C0D0, text: 0xECEFF4, 0xC5CCD8, 0x8591A8,
                      backdrop: [0x303746, 0x242933, 0x1E232C], glows: [0x2E5A6A, 0x3E4A6A])
        case .mocha:
            Self.make(0x11111B, 0x181825, 0x1E1E2E, 0x313244, accent: 0xCBA6F7, text: 0xCDD6F4, 0xA6ADC8, 0x7480A0,
                      backdrop: [0x1E1E2E, 0x11111B, 0x0C0C14], glows: [0x4A3A7A, 0x7A3A5A])
        case .rosePine:
            Self.make(0x191724, 0x1F1D2E, 0x26233A, 0x2A2740, accent: 0xEBBCBA, text: 0xE0DEF4, 0xB0ACC8, 0x7E7A98,
                      backdrop: [0x26233A, 0x191724, 0x131120], glows: [0x6A3A4A, 0x3A3A7A])
        case .everforest:
            Self.make(0x232A2E, 0x2D353B, 0x343F44, 0x3D484D, accent: 0xA7C080, text: 0xEFE6CE, 0xC2CBB6, 0x859289,
                      backdrop: [0x2D3A37, 0x232A2E, 0x1C2226], glows: [0x3A5A3A, 0x4A4A2A])
        case .kanagawa:
            Self.make(0x16161D, 0x1F1F28, 0x2A2A37, 0x363646, accent: 0x7E9CD8, text: 0xDCD7BA, 0xC8C093, 0x8A8780,
                      backdrop: [0x252535, 0x16161D, 0x101016], glows: [0x2A3A6A, 0x5A3A2A])
        case .synthwave:
            Self.make(0x1A1426, 0x241B35, 0x2B2140, 0x372A52, accent: 0xFF4FB8, text: 0xF4EEFF, 0xC3B5E0, 0x8E7FB4,
                      backdrop: [0x2E1A4A, 0x1A1426, 0x0E0A18], glows: [0x6A1A6E, 0x0A3C6E])
        case .materialOcean:
            Self.make(0x0F111A, 0x151823, 0x1B2030, 0x252B3D, accent: 0x82AAFF, text: 0xE6EEF7, 0xA7B4C8, 0x70809A,
                      backdrop: [0x1A2238, 0x0F111A, 0x0A0C13], glows: [0x1A3A7A, 0x2A2A6A])
        case .forest:
            Self.make(0x060D0A, 0x0C1612, 0x121F1A, 0x1A2B24, accent: 0x5CE0A0, text: 0xEFFAF4, 0x9DBBAE, 0x65857A,
                      backdrop: [0x0C2218, 0x060D0A, 0x040807], glows: [0x0E5A3A, 0x1A4A4A])
        case .amethyst:
            Self.make(0x0E0916, 0x16102A, 0x1D1536, 0x281D4A, accent: 0xA67CFF, text: 0xF3EEFF, 0xB6A8D6, 0x7F72A6,
                      backdrop: [0x241648, 0x0E0916, 0x08050E], glows: [0x4A2A9A, 0x7A2A8A])
        case .deepOcean:
            Self.make(0x061214, 0x0B1C20, 0x10262B, 0x193640, accent: 0x3DD6D0, text: 0xEAFAF9, 0x9CC0C2, 0x66898D,
                      backdrop: [0x0A2A30, 0x061214, 0x040C0E], glows: [0x0A5A62, 0x0A3A6A])
        case .rose:
            Self.make(0x12080C, 0x1C0E14, 0x25141C, 0x331C27, accent: 0xFF7AA8, text: 0xFFF0F5, 0xCBA5B4, 0x94707E,
                      backdrop: [0x2E1020, 0x12080C, 0x0C0508], glows: [0x7A1A4A, 0x4A1A6A])
        case .amber:
            Self.make(0x120D06, 0x1C150A, 0x261D0E, 0x342814, accent: 0xF2B33D, text: 0xFFF6E6, 0xC9B48E, 0x927F5C,
                      backdrop: [0x2E2008, 0x120D06, 0x0C0804], glows: [0x6A4A0A, 0x5A2A0A])
        }
    }
}

/// The raw values of the theme in force. Every screen reads these through `ColorTokens`, never directly.
struct ThemePalette: Sendable {
    var background: UInt32   // the stage
    var panel: UInt32        // the sidebar and the player plate
    var surface: UInt32      // panels inside a page
    var card: UInt32
    var elevated: UInt32     // controls and raised rows
    var accent: UInt32
    /// Live and on-air marks: the accent, except in Blackout, where red is kept for live and danger alone.
    var live: UInt32
    var text: UInt32
    var textSecondary: UInt32
    var textTertiary: UInt32
    var bar: UInt32
    var glass: UInt32        // menus and dialogs
    /// Strength of the bright top-edge hairline on raised controls.
    var highlight: Double
    /// Strength of the top-lit sheen on chrome.
    var sheen: Double = 0
    /// Content areas are transparent so the stage shows through; surfaces themselves are flat ink, never frosted glass.
    var glassy = true
    var nativeGlass = false
    /// A lit stage behind the pages: three colours corner to corner and two soft glows. Empty for a flat theme.
    var backdrop: [UInt32] = []
    var glows: [UInt32] = []
}

/// What the person chose that changes the look (accent, contrast) and what the system says (Increase Contrast, Reduce Transparency).
final class ThemeState: @unchecked Sendable {
    var userContrast = false
    var systemContrast = false
    /// Frosted materials only, never Liquid Glass (Settings > Appearance).
    var frostedOnly = false
    var userAccent: Color?
    var highContrast: Bool { userContrast || systemContrast }
}

enum ThemeStore {
    static let state = ThemeState()
    private static let current = Locked(LaydioTheme.obsidian.palette)
    /// The theme in force; set by `AppSettings` at launch and when the person picks another.
    static var palette: ThemePalette { current.value }
    static func apply(_ theme: LaydioTheme) { current.value = theme.palette }
}
