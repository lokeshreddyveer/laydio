#if os(iOS)
import SwiftUI

/// The look of the full-screen player's ground. "Cover" follows the song; the rest are fixed colours so a person who likes one room keeps it.
/// Only the atmosphere and the accent change: layout, text and controls are the same in every theme, and every colour keeps white text at 4.5 : 1 or better.
enum LaydioNowPlayingTheme: String, CaseIterable, Identifiable {
    case cover, vivid, graphite, midnight, forest, plum, dusk, cinema

    static let defaultsKey = "laydio.nowPlaying.theme"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .cover: Localized.string("Cover")
        case .vivid: Localized.string("Vivid cover")
        case .graphite: Localized.string("Graphite")
        case .midnight: Localized.string("Midnight")
        case .forest: Localized.string("Forest")
        case .plum: Localized.string("Plum")
        case .dusk: Localized.string("Dusk")
        case .cinema: Localized.string("Cinema black")
        }
    }

    var symbol: String {
        switch self {
        case .cover: "photo"
        case .vivid: "sparkles"
        case .graphite: "circle.lefthalf.filled"
        case .midnight: "moon.stars"
        case .forest: "leaf"
        case .plum: "circle.hexagongrid"
        case .dusk: "sunset"
        case .cinema: "circle.fill"
        }
    }

    /// Whether the soft copy of the cover shows in the ground.
    var showsCover: Bool { self == .cover || self == .vivid }

    func palette(from cover: MusicArtworkPalette) -> MusicArtworkPalette {
        typealias C = MusicArtworkPalette.RGB
        func fixed(_ base: C, _ glow: C, _ accent: C, mono: Bool = false) -> MusicArtworkPalette {
            MusicArtworkPalette(base: base, glow: glow, accent: accent, isMonochrome: mono)
        }
        switch self {
        case .cover: return cover
        case .vivid:
            func lift(_ c: C) -> C { let h = c.hsv; return C(h: h.h, s: min(1, h.s * 1.15), v: min(0.56, max(h.v, 0.2) * 1.3)) }
            var p = cover; p.base = lift(cover.base); p.glow = lift(cover.glow); return p
        case .graphite: return fixed(C(r: 0.17, g: 0.17, b: 0.18), C(r: 0.09, g: 0.09, b: 0.10), C(r: 0.95, g: 0.94, b: 0.92), mono: true)
        case .midnight: return fixed(C(r: 0.07, g: 0.12, b: 0.27), C(r: 0.04, g: 0.20, b: 0.40), C(r: 0.64, g: 0.80, b: 1.0))
        case .forest: return fixed(C(r: 0.05, g: 0.18, b: 0.13), C(r: 0.09, g: 0.30, b: 0.20), C(r: 0.64, g: 0.92, b: 0.74))
        case .plum: return fixed(C(r: 0.21, g: 0.09, b: 0.26), C(r: 0.34, g: 0.11, b: 0.40), C(r: 0.92, g: 0.74, b: 1.0))
        case .dusk: return fixed(C(r: 0.26, g: 0.10, b: 0.19), C(r: 0.10, g: 0.14, b: 0.34), C(r: 1.0, g: 0.76, b: 0.84))
        case .cinema: return fixed(C(r: 0, g: 0, b: 0), C(r: 0.03, g: 0.03, b: 0.035), C(r: 1, g: 1, b: 1), mono: true)
        }
    }

    /// A small round swatch for the menu and pickers.
    var swatch: [Color] {
        let p = palette(from: .neutral)
        return [p.base.color, p.glow.color]
    }
}
#endif
