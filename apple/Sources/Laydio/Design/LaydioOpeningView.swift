import SwiftUI

/// Laydio's opening: the stage goes dark, a pool of accent light blooms, the level-meter mark rises in it, the wordmark tightens into place
/// and "Life in rhythm." fades up beneath. About 2.8 s; a click or key skips it; under Reduce Motion it is a short fade.
struct LaydioOpeningView: View {
    let finish: () -> Void
    @Environment(\.laydioAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var systemReduce
    @State private var start = Date()
    @State private var done = false

    private var reduce: Bool { BrandMotion.reduced(systemReduce) }
    private var length: Double { reduce ? 0.9 : 2.8 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
            let t = context.date.timeIntervalSince(start)
            stage(t)
                .onChange(of: t >= length) { _, over in if over { end() } }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { end() }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress { _ in end(); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Laydio. Life in rhythm."))
    }

    @ViewBuilder private func stage(_ t: Double) -> some View {
        let e = OpeningEasing.self
        // Phases (seconds): light 0-0.9, mark 0.25-1.1, wordmark 0.6-1.4, tagline 1.1-1.7, curtain lifts 2.3-2.8.
        let light = reduce ? 1 : e.easeOut(t / 0.9)
        let mark = reduce ? 1 : e.easeOut((t - 0.25) / 0.85)
        let word = reduce ? 1 : e.easeOut((t - 0.6) / 0.8)
        let tag = reduce ? 1 : e.easeInOut((t - 1.1) / 0.6)
        let lift = reduce ? e.easeInOut((t - 0.5) / 0.4) : e.easeInOut((t - 2.3) / 0.5)
        ZStack {
            ColorTokens.background
            RadialGradient(colors: [accent.opacity(0.22 * light), accent.opacity(0.05 * light), .clear], center: .center, startRadius: 0, endRadius: 420 + 260 * light)
                .scaleEffect(0.8 + 0.2 * light)
            VStack(spacing: 18) {
                HStack(spacing: 16) {
                    LaydioWaveMark(animated: !reduce)
                        .frame(width: 54, height: 54)
                        .scaleEffect(0.6 + 0.4 * mark)
                        .opacity(mark)
                        .shadow(color: accent.opacity(0.7 * mark), radius: 24)
                    Text(verbatim: "laydio")
                        .font(.system(size: 68, weight: .bold, design: .serif))
                        .tracking(-1.2 + 10 * (1 - word))
                        .foregroundStyle(ColorTokens.textPrimary)
                        .opacity(word)
                        .blur(radius: 8 * (1 - word))
                }
                Text(verbatim: "Life in rhythm.")
                    .font(.laydio(19, weight: .regular, design: .serif).italic())
                    .tracking(1.5)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .opacity(tag)
                    .offset(y: 8 * (1 - tag))
            }
            .scaleEffect(1 + 0.06 * lift)
        }
        .opacity(1 - lift)
    }

    private func end() {
        guard !done else { return }
        done = true
        finish()
    }
}
