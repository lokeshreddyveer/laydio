import Foundation
import CoreGraphics

/// The colours Now Playing takes from a cover: a deep base for the atmosphere, a second glow, and an accent bright enough for controls.
/// Worked out once per cover off the main thread from a 16 × 16 sample and cached, so a song change costs one tiny bitmap and no blur passes.
/// Every colour is clamped for contrast: the atmosphere stays dark enough for white text (at least 4.5 : 1), the accent light enough to read on it.
struct MusicArtworkPalette: Sendable, Equatable {
    struct RGB: Sendable, Equatable {
        var r: Double, g: Double, b: Double
        /// WCAG relative luminance.
        var luminance: Double {
            func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        }
        var hsv: (h: Double, s: Double, v: Double) {
            let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
            var h = 0.0
            if d > 0 {
                if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
                else if mx == g { h = (b - r) / d + 2 }
                else { h = (r - g) / d + 4 }
                h /= 6; if h < 0 { h += 1 }
            }
            return (h, mx == 0 ? 0 : d / mx, mx)
        }
        init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
        init(h: Double, s: Double, v: Double) {
            let i = Int(h * 6) % 6, f = h * 6 - Double(Int(h * 6)), p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
            switch i {
            case 0: (r, g, b) = (v, t, p)
            case 1: (r, g, b) = (q, v, p)
            case 2: (r, g, b) = (p, v, t)
            case 3: (r, g, b) = (p, q, v)
            case 4: (r, g, b) = (t, p, v)
            default: (r, g, b) = (v, p, q)
            }
        }
        /// Contrast ratio against another colour.
        func contrast(with o: RGB) -> Double {
            let a = luminance, b = o.luminance
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    /// The atmosphere's main colour (top of the screen).
    var base: RGB
    /// A second colour for the lower glow.
    var glow: RGB
    /// Controls and the progress fill.
    var accent: RGB
    /// True when the cover is close to black and white: the screen keeps neutral greys rather than inventing a colour.
    var isMonochrome: Bool

    static let neutral = MusicArtworkPalette(base: RGB(r: 0.14, g: 0.14, b: 0.15), glow: RGB(r: 0.09, g: 0.09, b: 0.1),
                                             accent: RGB(r: 0.95, g: 0.94, b: 0.92), isMonochrome: true)

    /// The darkest the atmosphere may go before it reads as plain black, and the brightest it may be while white text still reads on it.
    static let baseValue: ClosedRange<Double> = 0.22...0.42
    static let white = RGB(r: 1, g: 1, b: 1)

    /// Works the palette out of a bitmap (any size: it is drawn into 16 × 16 first). Pure; safe on any thread.
    static func make(from image: CGImage) -> MusicArtworkPalette {
        let side = 16
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return .neutral }
        var colours: [RGB] = []
        colours.reserveCapacity(side * side)
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 0 {
            colours.append(RGB(r: Double(px[i]) / 255, g: Double(px[i + 1]) / 255, b: Double(px[i + 2]) / 255))
        }
        return make(from: colours)
    }

    /// The palette of a list of sampled colours. Buckets hues into twelve slices; the heaviest coloured slice is the base, the next distinct one the glow,
    /// the most vivid the accent. Almost grey covers stay grey.
    static func make(from colours: [RGB]) -> MusicArtworkPalette {
        guard !colours.isEmpty else { return .neutral }
        struct Bucket { var weight = 0.0; var r = 0.0, g = 0.0, b = 0.0; var vivid = 0.0; var vividColour = RGB(r: 0, g: 0, b: 0) }
        var buckets = [Bucket](repeating: Bucket(), count: 12)
        var coloured = 0.0
        for c in colours {
            let (h, s, v) = c.hsv
            guard s > 0.18, v > 0.12 else { continue }
            let w = s * (0.35 + v)
            let k = min(11, Int(h * 12))
            buckets[k].weight += w; buckets[k].r += c.r * w; buckets[k].g += c.g * w; buckets[k].b += c.b * w
            let vivid = s * v
            if vivid > buckets[k].vivid { buckets[k].vivid = vivid; buckets[k].vividColour = c }
            coloured += 1
        }
        // Fewer than a tenth of the samples carry colour: a black-and-white cover keeps a neutral screen.
        guard coloured / Double(colours.count) >= 0.1 else { return neutral }
        let order = buckets.indices.filter { buckets[$0].weight > 0 }.sorted { buckets[$0].weight > buckets[$1].weight }
        func mean(_ k: Int) -> RGB { let b = buckets[k]; return RGB(r: b.r / b.weight, g: b.g / b.weight, b: b.b / b.weight) }
        let first = order[0]
        // The glow is the next heavy slice at least two slices away in hue (else a darker shade of the base).
        let second = order.dropFirst().first { k in let d = abs(k - first); return min(d, 12 - d) >= 2 }
        let vividKey = order.max { buckets[$0].vivid < buckets[$1].vivid } ?? first
        let base = clampBase(mean(first))
        let glow = second.map { clampBase(mean($0), darker: true) } ?? clampBase(mean(first), darker: true, shift: 0.04)
        let accent = clampAccent(buckets[vividKey].vividColour, on: base)
        return MusicArtworkPalette(base: base, glow: glow, accent: accent, isMonochrome: false)
    }

    /// Keeps a colour inside the atmosphere's brightness range, with a little saturation lift so the screen feels like the cover, not like mud.
    static func clampBase(_ c: RGB, darker: Bool = false, shift: Double = 0) -> RGB {
        var (h, s, v) = c.hsv
        h = (h + shift).truncatingRemainder(dividingBy: 1)
        s = min(0.85, max(0.25, s * 1.1))
        v = min(baseValue.upperBound, max(baseValue.lowerBound, v * 0.55)) * (darker ? 0.7 : 1)
        var out = RGB(h: h, s: s, v: v)
        // White text must keep 4.5 : 1 on it.
        while out.contrast(with: white) < 4.5, v > 0.05 { v -= 0.03; out = RGB(h: h, s: s, v: v) }
        return out
    }

    /// The accent: the cover's most vivid colour, lifted until it reads on the base (3 : 1, the non-text contrast for controls).
    static func clampAccent(_ c: RGB, on base: RGB) -> RGB {
        var (h, s, v) = c.hsv
        s = min(0.9, max(0.35, s))
        v = max(0.75, v)
        var out = RGB(h: h, s: s, v: v)
        while out.contrast(with: base) < 3, s > 0.1 { s -= 0.08; v = min(1, v + 0.04); out = RGB(h: h, s: s, v: v) }
        return out
    }
}

/// Palettes by cover address, worked out once and kept for the last 64 covers.
actor MusicArtworkPaletteCache {
    static let shared = MusicArtworkPaletteCache()
    static let limit = 64
    private var entries: [String: MusicArtworkPalette] = [:]
    private var order: [String] = []
    private var flights: [String: Task<MusicArtworkPalette?, Never>] = [:]

    /// A palette already worked out, without waiting.
    nonisolated func cached(_ address: String) -> MusicArtworkPalette? { MusicArtworkPaletteMemory.shared.get(address) }

    /// The palette of a cover: from memory, else loads a small copy of the cover and samples it here, off the main thread.
    func palette(for address: String) async -> MusicArtworkPalette? {
        if let hit = entries[address] { return hit }
        if let f = flights[address] { return await f.value }
        let task = Task<MusicArtworkPalette?, Never> {
            guard let img = await MusicArtworkService.shared.load(address, targetPixelSize: 64) else { return nil }
            return MusicArtworkPalette.make(from: img.cg)
        }
        flights[address] = task
        let p = await task.value
        flights[address] = nil
        if let p {
            entries[address] = p
            order.append(address)
            if order.count > Self.limit { let old = order.removeFirst(); entries[old] = nil }
            MusicArtworkPaletteMemory.shared.set(address, p)
        }
        return p
    }
}

/// A lock-guarded mirror of the cache, so a view can paint a known palette on its first frame without an await.
final class MusicArtworkPaletteMemory: @unchecked Sendable {
    static let shared = MusicArtworkPaletteMemory()
    private let lock = NSLock()
    private var map: [String: MusicArtworkPalette] = [:]
    private var order: [String] = []
    func get(_ k: String) -> MusicArtworkPalette? { lock.lock(); defer { lock.unlock() }; return map[k] }
    func set(_ k: String, _ p: MusicArtworkPalette) {
        lock.lock(); defer { lock.unlock() }
        if map[k] == nil { order.append(k) }
        map[k] = p
        if order.count > MusicArtworkPaletteCache.limit { map[order.removeFirst()] = nil }
    }
}
