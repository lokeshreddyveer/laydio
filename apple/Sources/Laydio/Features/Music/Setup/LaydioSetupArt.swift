import SwiftUI

// The vector scenery of the first-run setup. Every picture is drawn from paths, gradients and text in a Canvas: no images, no video, no files to load. They move at a low
// frame rate, stand still under Reduce Motion, and cost nothing once the step is left.

/// Which picture a setup step shows.
enum LaydioSetupScene: Int, CaseIterable {
    case languages, genres, artists, listening, finish
}

/// Behind the whole setup: graphite, not colour. Two very faint pools of pale light drift on slow paths over near-black, and a soft vignette keeps the edges dark. The accent is not used here at all.
struct LaydioSetupBackdrop: View {
    var phase: Double = 0
    @Environment(\.accessibilityReduceMotion) private var systemReduce

    var body: some View {
        let reduce = BrandMotion.reduced(systemReduce)
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduce)) { ctx in
            let t = reduce ? 0 : ctx.date.timeIntervalSinceReferenceDate * 0.09
            Canvas { c, size in
                let m = max(size.width, size.height)
                let pools: [(Double, Double, Double)] = [(0.0, 0.07, 0.85), (2.4, 0.04, 0.7)]
                for (i, p) in pools.enumerated() {
                    let a = t + p.0 + phase * 0.9
                    let x = size.width * (0.5 + 0.3 * sin(a * (1 + Double(i) * 0.3)))
                    let y = size.height * (0.3 + 0.12 * cos(a * 0.8)) + (i == 1 ? size.height * 0.32 : 0)
                    let r = m * p.2
                    c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                           with: .radialGradient(Gradient(colors: [Color.white.opacity(p.1), .clear]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The picture at the head of a step. Line and dot work in warm white on the dark, with the accent kept for one small travelling signal, the way a single light stays lit on a console.
/// `energy` (0...1) is how much the person has chosen so far, so the picture answers each pick.
struct LaydioSetupArt: View {
    let scene: LaydioSetupScene
    var energy: Double = 0
    private let accent = Color(red: 0.76, green: 0.89, blue: 1.0)   // pale ice: one cool signal, never the app orange
    @Environment(\.accessibilityReduceMotion) private var systemReduce
    @State private var born = Date()

    private static let scripts = ["తెలుగు", "हिन्दी", "தமிழ்", "ಕನ್ನಡ", "മലയാളം", "ਪੰਜਾਬੀ", "বাংলা", "मराठी", "ગુજરાતી", "English", "Español", "한국어", "日本語", "العربية", "Français", "Português"]
    private var ink: Color { ColorTokens.textPrimary }

    var body: some View {
        let reduce = BrandMotion.reduced(systemReduce)
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduce)) { ctx in
            let t = reduce ? 1.2 : ctx.date.timeIntervalSinceReferenceDate
            let age = reduce ? 5 : ctx.date.timeIntervalSince(born)
            Canvas { c, size in
                switch scene {
                case .languages: lanes(&c, size, t)
                case .genres: spectrum(&c, size, t)
                case .artists: ripple(&c, size, t)
                case .listening: blend(&c, size, t)
                case .finish: burst(&c, size, age, t)
                }
            }
        }
        .onChange(of: scene) { _, _ in born = Date() }
        .accessibilityHidden(true)
    }

    // MARK: languages: three lanes of scripts drifting past a quiet centre

    private func lanes(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let words = Self.scripts
        for lane in 0..<3 {
            let y = size.height * (0.2 + 0.3 * CGFloat(lane))
            let speed = (lane == 1 ? -14.0 : 10.0 + Double(lane) * 5)
            let step: CGFloat = 138
            let total = step * CGFloat(words.count)
            let shift = CGFloat((t * speed).truncatingRemainder(dividingBy: Double(total)))
            for i in 0..<words.count {
                let w = words[(i + lane * 5) % words.count]
                var x = CGFloat(i) * step + shift
                x = x.truncatingRemainder(dividingBy: total); if x < 0 { x += total }
                x -= step
                let d = abs(x - size.width / 2) / (size.width / 2)
                let fade = max(0, 1 - pow(d, 1.6))
                let center = max(0, 1 - d * 3.2)
                let font = 15 + 9 * center
                let text = c.resolve(Text(verbatim: w).font(.system(size: font, weight: center > 0.4 ? .medium : .regular)).foregroundColor(ink.opacity(0.1 + 0.6 * fade + 0.3 * center)))
                c.draw(text, at: CGPoint(x: x, y: y))
            }
        }
        // the one lit point
        let p = CGPoint(x: size.width / 2, y: size.height / 2)
        c.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y + 40 - 2.5, width: 5, height: 5)), with: .color(accent.opacity(0.5 + 0.5 * energy)))
    }

    // MARK: genres: a ring of fine bars with one small light travelling round it

    private func spectrum(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        let r0 = min(size.width, size.height) * 0.24, reach = min(size.width, size.height) * 0.24
        let bars = 96
        let head = (t * 0.45).truncatingRemainder(dividingBy: 1) * Double(bars)
        for k in 0..<bars {
            let a = Double(k) / Double(bars) * 2 * .pi - .pi / 2
            let wobble = 0.5 + 0.5 * sin(t * 1.8 + Double(k) * 0.37 + sin(Double(k) * 0.8 + t * 0.6))
            let h = reach * (0.06 + (0.2 + 0.8 * energy) * wobble * (0.35 + 0.65 * abs(sin(Double(k) * 0.19))))
            var p = Path()
            p.move(to: CGPoint(x: mid.x + CGFloat(cos(a)) * r0, y: mid.y + CGFloat(sin(a)) * r0))
            p.addLine(to: CGPoint(x: mid.x + CGFloat(cos(a)) * (r0 + h), y: mid.y + CGFloat(sin(a)) * (r0 + h)))
            var gap = abs(Double(k) - head); gap = min(gap, Double(bars) - gap)
            let lit = max(0, 1 - gap / 4)
            c.stroke(p, with: .color(lit > 0.05 ? accent.opacity(0.35 + 0.65 * lit) : ink.opacity(0.14 + 0.4 * wobble * (0.4 + 0.6 * energy))), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }

    // MARK: artists: a field of dots that a ripple of sound crosses

    private func ripple(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let cols = 29, rows = 13
        let dx = size.width / CGFloat(cols + 1), dy = min(dx, size.height / CGFloat(rows + 1))
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        let reach = Double(size.width) * 0.5
        for r in 0..<rows {
            for k in 0..<cols {
                let p = CGPoint(x: dx * CGFloat(k + 1), y: mid.y + (CGFloat(r) - CGFloat(rows - 1) / 2) * dy)
                let d = hypot(Double(p.x - mid.x), Double(p.y - mid.y))
                let wave = sin(d * 0.085 - t * 2.4)
                let crest = max(0, wave)
                let falloff = max(0, 1 - d / reach)
                let radius = 0.9 + 2.3 * crest * falloff + 0.6 * energy * falloff
                let front = crest > 0.96 && falloff > 0.25
                c.fill(Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)),
                       with: .color(front ? accent.opacity(0.9) : ink.opacity((0.12 + 0.62 * crest) * (0.25 + 0.75 * falloff))))
            }
        }
    }

    // MARK: listening: one song handing over to the next on the beat

    private func blend(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let midY = size.height / 2
        let cross = size.width * (0.5 + 0.26 * sin(t * 0.5))
        let band = size.width * 0.22
        func mix(_ x: CGFloat) -> CGFloat { let u = min(max((x - cross + band) / (2 * band), 0), 1); return u * u * (3 - 2 * u) }
        var x: CGFloat = 0
        while x <= size.width {
            var g = Path(); g.move(to: CGPoint(x: x, y: midY - size.height * 0.34)); g.addLine(to: CGPoint(x: x, y: midY + size.height * 0.34))
            c.stroke(g, with: .color(ink.opacity(0.05)), lineWidth: 1); x += size.width / 16
        }
        for song in 0..<2 {
            var p = Path()
            var px: CGFloat = 0
            while px <= size.width {
                let m = song == 0 ? 1 - mix(px) : mix(px)
                let f = song == 0 ? 0.045 : 0.06
                let y = midY + CGFloat(sin(Double(px) * f + t * (song == 0 ? 3 : 3.4)) * Double(size.height * 0.3) * Double(m) * (0.7 + 0.3 * sin(Double(px) * 0.013 + t)))
                if px == 0 { p.move(to: CGPoint(x: px, y: y)) } else { p.addLine(to: CGPoint(x: px, y: y)) }
                px += 3
            }
            c.stroke(p, with: .color(ink.opacity(song == 0 ? 0.9 : 0.38)), style: StrokeStyle(lineWidth: song == 0 ? 1.8 : 1.2, lineCap: .round, lineJoin: .round))
        }
        c.fill(Path(ellipseIn: CGRect(x: cross - 4, y: midY - 4, width: 8, height: 8)), with: .color(accent))
    }

    // MARK: finish: one burst of fine lines from the centre

    private func burst(_ c: inout GraphicsContext, _ size: CGSize, _ age: Double, _ t: Double) {
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        let e = OpeningEasing.easeOut(age / 1.2)
        let r = min(size.width, size.height) * 0.46
        for k in 0..<48 {
            let a = Double(k) / 48 * 2 * .pi
            let len = r * CGFloat(e) * (k % 4 == 0 ? 1 : (k % 2 == 0 ? 0.72 : 0.5))
            var p = Path()
            p.move(to: CGPoint(x: mid.x + CGFloat(cos(a)) * len * 0.4, y: mid.y + CGFloat(sin(a)) * len * 0.4))
            p.addLine(to: CGPoint(x: mid.x + CGFloat(cos(a)) * len, y: mid.y + CGFloat(sin(a)) * len))
            c.stroke(p, with: .color(ink.opacity((1 - e) * 0.55 + 0.1)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
        let core = 22 * CGFloat(0.5 + 0.5 * e)
        c.fill(Path(ellipseIn: CGRect(x: mid.x - core, y: mid.y - core, width: core * 2, height: core * 2)), with: .color(ink))
        let check = c.resolve(Text(Image(systemName: "checkmark")).font(.system(size: 20, weight: .bold)).foregroundColor(.black.opacity(OpeningEasing.smoothstep((age - 0.5) / 0.4))))
        c.draw(check, at: mid)
        c.fill(Path(ellipseIn: CGRect(x: mid.x - 3, y: mid.y - core - 14, width: 6, height: 6)), with: .color(accent))
    }
}

/// How each shuffle order arranges songs, as a small picture: the two colours are two artists. Smart keeps them apart, random lets them clump, suggestions add a spark.
struct LaydioShuffleGlyph: View {
    let mode: MusicShuffleMode
    var selected = false
    private let accent = Color(red: 0.76, green: 0.89, blue: 1.0)   // pale ice: one cool signal, never the app orange

    var body: some View {
        Canvas { c, size in
            let n = 10
            let pattern: [Int] = mode == .random ? [0, 0, 0, 1, 1, 0, 1, 1, 1, 0] : [0, 1, 0, 1, 0, 1, 0, 1, 0, 1]
            let gap = size.width / CGFloat(n)
            for i in 0..<n {
                let on = pattern[i] == 0
                let x = gap * (CGFloat(i) + 0.5)
                let h: CGFloat = size.height * (on ? 0.62 : 0.4)
                let rect = CGRect(x: x - gap * 0.28, y: size.height / 2 - h / 2, width: gap * 0.56, height: h)
                let isSuggestion = mode == .smartSuggest && (i == 4 || i == 8)
                c.fill(Path(roundedRect: rect, cornerRadius: gap * 0.28), with: .color(isSuggestion ? accent : (on ? ColorTokens.textPrimary.opacity(selected ? 0.9 : 0.6) : ColorTokens.textPrimary.opacity(0.28))))
                if isSuggestion {
                    let s = c.resolve(Text(Image(systemName: "sparkle")).font(.system(size: 9, weight: .bold)).foregroundColor(accent))
                    c.draw(s, at: CGPoint(x: x, y: rect.minY - 6))
                }
            }
        }
        .frame(height: 34)
        .accessibilityHidden(true)
    }
}

/// The one cool signal colour of the first-run screens (setup, consent, welcome): pale ice, so none of them takes the app's orange.
enum LaydioSetupInk {
    static let signal = Color(red: 0.76, green: 0.89, blue: 1.0)
}
