#if os(iOS)
import SwiftUI

/// Laydio's opening on iPhone and iPad. A pulse of light in the dark, waves that swell on two beats, the waves drawing together into the level-meter mark, the wordmark under it with one
/// light sweep, then the whole composition lifting into the app. The app is already starting underneath; nothing here waits on it and a tap ends it at once.
/// The first launch plays it all with haptics (`LaydioOpeningHaptics`); later cold launches play the same picture, silent; Reduce Motion fades a still logo.
struct LaydioTouchOpeningView: View {
    let finish: () -> Void
    @Environment(\.laydioAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var systemReduce
    @State private var style: LaydioOpeningStyle?
    @State private var started: Date?
    @State private var done = false
    @State private var haptics = LaydioOpeningHaptics()

    /// The launch screen's own black, so the first frame of the opening is the frame the system was already showing.
    private let launchBlack = Color(red: 0.02, green: 0.02, blue: 0.024)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                launchBlack
                if let style, let started {
                    TimelineView(.animation) { context in
                        let t = context.date.timeIntervalSince(started)
                        stage(t, style, geo.size)
                            .onChange(of: t >= style.length) { _, over in if over { end() } }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { end() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Laydio"))
        .task { await begin() }
        .onDisappear { haptics.stop() }
    }

    /// Decides the version, gets the haptic engine ready under the black, then starts the picture and the pattern on the same instant.
    private func begin() async {
        let defaults = UserDefaults.app
        let chosen = LaydioOpeningStyle.decide(firstLaunch: LaydioOpeningLaunch.isFirstLaunch(defaults), reduceMotion: BrandMotion.reduced(systemReduce))
        var hapticsReady = false
        if chosen.playsHaptics {
            LaydioOpeningLaunch.markSeen(defaults)
            hapticsReady = await haptics.prepare()
        }
        guard !done else { return }
        style = chosen
        started = Date()
        if hapticsReady { haptics.play() }
    }

    private func end() {
        guard !done else { return }
        done = true
        haptics.stop()
        finish()
    }

    // MARK: the picture

    @ViewBuilder private func stage(_ t: Double, _ style: LaydioOpeningStyle, _ size: CGSize) -> some View {
        let e = OpeningEasing.self
        let B = LaydioOpeningBeats.self
        let full = style != .still
        // The brief and still versions show the finished composition: every keyframe is already behind them.
        let c = full ? t : 10
        let m = Self.markSide(for: size)
        let lockup = size.width >= 700
        let lift: Double = switch style {
        case .full, .brief: e.easeInOut((t - B.liftStart) / (B.total - B.liftStart))
        case .still: e.easeInOut((t - 0.4) / 0.3)
        }
        let fadeIn = style == .still ? e.easeOut(t / 0.25) : 1
        let kick = Self.kick(c, at: B.reveal, rate: 7)
        let atmosphere = e.easeOut((c - 0.4) / 0.9)
        let word = e.easeOut((c - 1.2) / 0.5)
        let markIn = OpeningEasing.smoothstep((c - 1.05) / 0.15)
        let markScale = 0.8 + 0.2 * e.easeOut((c - 1.05) / 0.25) + 0.05 * kick
        let center = CGPoint(x: size.width / 2, y: size.height / 2 - (lockup ? 0 : m * 0.45))

        ZStack {
            // soft atmosphere: the theme's accent pooling in the dark, growing after the first pulse
            RadialGradient(colors: [accent.opacity(0.17 * atmosphere + 0.22 * kick), accent.opacity(0.04 * atmosphere), .clear], center: UnitPoint(x: 0.5, y: center.y / max(size.height, 1)), startRadius: 0, endRadius: min(size.width, size.height) * (0.55 + 0.25 * atmosphere))
            if full {
                Canvas { ctx, sz in Self.drawPulseAndWaves(&ctx, sz, t: t, center: center, accent: accent, m: m) }
            }
            lockupView(m: m, lockup: lockup, word: word, sweep: full ? e.smoothstep((c - B.sweepStart) / (B.sweepEnd - B.sweepStart)) : 2, markIn: markIn, markScale: markScale, reveal: full)
                .position(x: size.width / 2, y: lockup ? size.height / 2 : size.height / 2 + m * 0.15)
        }
        .scaleEffect(1 + (style == .still ? 0 : 0.05) * lift)
        .opacity((1 - lift) * fadeIn)
    }

    /// The mark and the wordmark together: stacked on a phone, side by side on an iPad.
    @ViewBuilder private func lockupView(m: CGFloat, lockup: Bool, word: Double, sweep: Double, markIn: Double, markScale: Double, reveal: Bool) -> some View {
        let mark = LaydioWaveMark(animated: false)
            .frame(width: m, height: m)
            .scaleEffect(markScale)
            .opacity(markIn)
            .shadow(color: accent.opacity(0.55 * markIn), radius: m * 0.3)
        let text = Text(verbatim: "laydio")
            .font(.system(size: lockup ? m : m * 0.9, weight: .bold, design: .serif))
            .tracking(reveal ? (-m * 0.02 + m * 0.12 * (1 - word)) : -m * 0.02)
            .foregroundStyle(ColorTokens.textPrimary)
        let wordmark = text
            .opacity(word)
            .shadow(color: accent.opacity(0.28 * word), radius: m * 0.25)
            .overlay { sweepBand(progress: sweep).mask(text).allowsHitTesting(false) }
        if lockup {
            HStack(spacing: m * 0.32) { mark; wordmark }
        } else {
            VStack(spacing: m * 0.28) { mark; wordmark }
        }
    }

    /// One band of light crossing the wordmark once.
    @ViewBuilder private func sweepBand(progress: Double) -> some View {
        if progress > 0, progress < 1 {
            GeometryReader { g in
                LinearGradient(colors: [.clear, .white.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * 0.4)
                    .offset(x: -g.size.width * 0.4 + g.size.width * 1.4 * progress)
            }
        }
    }

    // MARK: pieces

    /// The mark's side, in proportion to the screen (not stretched to fill it): a phone gets about a fifth of its width, an iPad about a tenth of its short side.
    static func markSide(for size: CGSize) -> CGFloat {
        let short = min(size.width, size.height)
        return min(max(short * (size.width >= 700 ? 0.11 : 0.19), 56), 124)
    }

    /// A pulse that jumps to 1 at `at` and falls away: how the picture lands on a beat.
    static func kick(_ t: Double, at: Double, rate: Double = 9) -> Double { t >= at ? exp(-(t - at) * rate) : 0 }

    /// The first pulse of light, then the waves: they swell on the two rhythm beats, then shrink in length and height towards the mark until they are a point at the reveal.
    private static func drawPulseAndWaves(_ ctx: inout GraphicsContext, _ size: CGSize, t: Double, center: CGPoint, accent: Color, m: CGFloat) {
        let e = OpeningEasing.self, B = LaydioOpeningBeats.self
        // awakening: a core of light that opens and settles
        let open = e.easeOut(t / 0.4)
        let core = max(0, (1 - e.smoothstep((t - 0.15) / 0.5) * 0.65)) * (t < 1.2 ? 1 : 0)
        if core > 0 {
            let r = 8 + 60 * open
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(colors: [accent.opacity(0.85 * core), accent.opacity(0.0)]), center: center, startRadius: 0, endRadius: r))
        }
        // rhythm → identity: the waves
        let appear = e.smoothstep((t - 0.38) / 0.2)
        let conv = e.easeIn((t - 0.85) / (B.reveal - 0.85))
        guard appear > 0, conv < 1 else { return }
        let beat = B.rhythm.map { kick(t, at: $0, rate: 8) }.max() ?? 0
        let span = (size.width * 0.5 - m * 0.4) * (1 - conv) + m * 0.4
        let amp = (m * 0.5 + size.width * 0.03 * beat) * (0.35 + 0.65 * beat + 0.15) * (1 - conv)
        for k in 0..<5 {
            let kf = Double(k)
            var path = Path()
            var x = -span
            while x <= span {
                let u = (x + span) / (2 * span)
                let envelope = pow(sin(.pi * u), 1.6)
                let y = sin(Double(x) / (22 + kf * 7) + t * (3.2 + kf * 0.6) + kf * 1.1) * Double(amp) * envelope * (1 - kf * 0.12)
                let p = CGPoint(x: center.x + x, y: center.y + CGFloat(y))
                if x == -span { path.move(to: p) } else { path.addLine(to: p) }
                x += 4
            }
            ctx.stroke(path, with: .color(accent.opacity((0.75 - kf * 0.12) * appear * (1 - conv * conv))), style: StrokeStyle(lineWidth: k == 0 ? 2 : 1.25, lineCap: .round, lineJoin: .round))
        }
    }
}
#endif
