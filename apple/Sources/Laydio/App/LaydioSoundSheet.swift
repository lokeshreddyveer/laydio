#if os(iOS)
import SwiftUI

/// Sound on iPhone and iPad, opened from Now Playing: the equalizer as a curve you shape with a finger, its presets, then loudness, crossfade,
/// Automix, karaoke, and the deeper pages (tempo, pitch and reverb; the full equalizer). Every control changes the one player's real settings,
/// and nothing here claims an effect the engine cannot apply.
struct LaydioSoundSheet: View {
    let hub: MusicHub
    @Environment(\.dismiss) private var dismiss
    @Environment(\.laydioAccent) private var accent

    private var player: MusicPlayer { hub.player }
    private var settings: MusicSettings { hub.library.settings }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LaydioEqualizerCurve(hub: hub)
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                } header: {
                    eqHeader
                } footer: {
                    Text(Localized.string("The equalizer plays through the audio effects engine, so crossfade and gapless playback are off while it is on."))
                }
                Section(Localized.string("Sound")) {
                    NavigationLink {
                        MusicEffectsPopover(hub: hub).navigationTitle(Localized.string("Tempo, pitch and reverb")).navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(Localized.string("Tempo, pitch and reverb"), symbol: "dial.medium",
                            value: player.effects.isActive ? MusicEffectSettings.speedLabel(player.effects.speed) : Localized.string("Off"))
                    }
                    NavigationLink {
                        MusicEqualizerView(hub: hub).navigationTitle(Localized.string("Equalizer")).navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(Localized.string("Tone pad, widening and custom bands"), symbol: "slider.horizontal.below.square.filled.and.square", value: nil)
                    }
                    Toggle(isOn: Binding(get: { settings.normalizeVolume }, set: { hub.library.settings.normalizeVolume = $0; player.refreshNormalisation() })) {
                        row(Localized.string("Normalise volume"), symbol: "speaker.wave.2", value: nil)
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { crossfadeLength > 0 },
                                         set: { on in hub.library.settings.crossfadeSeconds = on ? Double(settings.player.crossfadeLength) : 0 })) {
                        row(Localized.string("Crossfade"), symbol: "arrow.left.arrow.right", value: nil)
                    }
                    if crossfadeLength > 0 {
                        HStack {
                            Slider(value: Binding(get: { crossfadeLength }, set: { v in
                                let n = Int(min(10, max(1, v.rounded())))
                                hub.library.settings.player.crossfadeLength = n
                                hub.library.settings.crossfadeSeconds = Double(n)
                            }), in: 1...10, step: 1)
                            .accessibilityLabel(Localized.string("Crossfade length"))
                            .accessibilityValue(Localized.string("%@ seconds", String(Int(crossfadeLength))))
                            Text(verbatim: "\(Int(crossfadeLength)) s").font(.callout.monospacedDigit()).frame(width: 40, alignment: .trailing)
                        }
                    }
                    Toggle(isOn: Binding(get: { settings.player.automix.enabled }, set: { on in
                        var a = settings.player.automix; a.enabled = on; player.setAutomix(a)
                    })) {
                        row(Localized.string("Automix"), symbol: "wand.and.stars", value: nil)
                    }
                    NavigationLink {
                        ScrollView { MusicAutomixSettingsSection(hub: hub).padding(16) }
                            .navigationTitle(Localized.string("Automix")).navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(Localized.string("Automix style and analysis"), symbol: "waveform.path", value: nil)
                    }
                } header: {
                    Text(Localized.string("Song transitions"))
                } footer: {
                    Text(Localized.string("Albums made to play without gaps, soundtracks and classical movements keep their own flow."))
                }
                Section {
                    NavigationLink {
                        ScrollView { MusicKaraokeSettingsSection(hub: hub).padding(16) }
                            .navigationTitle(Localized.string("Karaoke")).navigationBarTitleDisplayMode(.inline)
                    } label: {
                        row(Localized.string("Karaoke"), symbol: "music.mic", value: MusicKaraokeCenter.shared.isEnabled ? Localized.string("On") : Localized.string("Off"))
                    }
                } footer: {
                    Text(Localized.string("Karaoke lowers the voice on this device, only for songs it can separate."))
                }
            }
            .scrollContentBackground(.hidden)
            .background(ColorTokens.background.opacity(0.6))
            .navigationTitle(Localized.string("Sound"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { dismiss() } }
            }
        }
        .tint(accent)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.thinMaterial)
        .preferredColorScheme(.dark)
    }

    private var crossfadeLength: Double { MusicCrossfade.length(setting: settings.crossfadeSeconds) }

    private var eqHeader: some View {
        HStack {
            Text(Localized.string("Equalizer"))
            Spacer()
            Toggle(Localized.string("Equalizer"), isOn: Binding(get: { player.equalizer.enabled }, set: { on in
                var s = player.equalizer; s.enabled = on; try? player.setEqualizer(s)
            }))
            .labelsHidden()
        }
        .textCase(nil)
    }

    private func row(_ title: String, symbol: String, value: String?) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            if let value { Spacer(); Text(verbatim: value).foregroundStyle(.secondary) }
        }
    }
}

/// The equalizer as one curve: the real response of the seven bands (and the tone pad and custom bands), drawn on a log frequency scale.
/// Drag a band's handle up or down; the curve follows the finger and the sound changes when the finger lifts, so a drag never steps the audio.
/// Presets sit under it as chips; Reset flattens everything. VoiceOver gets each band as its own adjustable control.
struct LaydioEqualizerCurve: View {
    let hub: MusicHub
    @State private var draft: MusicEqualizerSettings?
    @State private var dragging: Int?
    @State private var error: String?
    @Environment(\.laydioAccent) private var accent

    private var player: MusicPlayer { hub.player }
    private var eq: MusicEqualizerSettings { draft ?? player.equalizer }
    private static let range = MusicEqualizerSettings.gainRange

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            graph.frame(height: 190)
            presets
            HStack {
                Text(verbatim: MusicEqualizerPresets.matching(eq.bands)?.title ?? Localized.string("Custom"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button(Localized.string("Reset")) { commit { $0.reset() } }
                    .font(.subheadline.weight(.bold))
                    .disabled(eq == MusicEqualizerSettings())
                    .accessibilityLabel(Localized.string("Reset the equalizer"))
            }
            if let error { Text(verbatim: error).font(.footnote).foregroundStyle(ColorTokens.danger) }
        }
        .buttonStyle(.borderless)
    }

    private var graph: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let centres = MusicEqualizerMath.bandCentres
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    // Grid: 0 dB and ±6 dB lines.
                    for db in [-6.0, 0, 6] {
                        var p = Path(); let y = yFor(db, h: size.height)
                        p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                        ctx.stroke(p, with: .color(.white.opacity(db == 0 ? 0.22 : 0.08)), style: StrokeStyle(lineWidth: 1, dash: db == 0 ? [] : [3, 4]))
                    }
                    let curve = MusicEqualizerMath.curve(eq, points: 96)
                    var line = Path()
                    for (i, db) in curve.enumerated() {
                        let pt = CGPoint(x: size.width * CGFloat(i) / CGFloat(curve.count - 1), y: yFor(db, h: size.height))
                        if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
                    }
                    var fill = line
                    fill.addLine(to: CGPoint(x: size.width, y: yFor(0, h: size.height)))
                    fill.addLine(to: CGPoint(x: 0, y: yFor(0, h: size.height)))
                    fill.closeSubpath()
                    let ink = eq.enabled ? accent : Color.white.opacity(0.45)
                    ctx.fill(fill, with: .linearGradient(Gradient(colors: [ink.opacity(0.35), ink.opacity(0.02)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    ctx.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                ForEach(Array(centres.enumerated()), id: \.offset) { i, hz in
                    let x = xFor(hz, w: w), y = yFor(eq.bands[i], h: h)
                    Circle().fill(dragging == i ? accent : Color.white)
                        .frame(width: dragging == i ? 20 : 14, height: dragging == i ? 20 : 14)
                        .shadow(color: .black.opacity(0.4), radius: 3)
                        .position(x: x, y: y)
                    Text(verbatim: MusicEqualizerLogic.bandLabel(hz)).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .position(x: x, y: h - 6)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let band = dragging ?? nearestBand(x: v.startLocation.x, w: w)
                    dragging = band
                    var d = eq
                    let db = dbFor(y: v.location.y, h: h)
                    d.bands[band] = (db * 2).rounded() / 2
                    d.enabled = true
                    draft = d
                }
                .onEnded { _ in
                    dragging = nil
                    if let d = draft { commit { $0 = d } }
                })
            .sensoryFeedback(.selection, trigger: dragging)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Localized.string("Equalizer curve"))
            .accessibilityChildren {
                HStack {
                    ForEach(Array(centres.enumerated()), id: \.offset) { i, hz in
                        Rectangle()
                            .accessibilityLabel(Localized.string("%@ hertz band", MusicEqualizerLogic.bandLabel(hz)))
                            .accessibilityValue(MusicEqualizerLogic.gainLabel(eq.bands[i]))
                            .accessibilityAdjustableAction { dir in
                                commit { s in
                                    s.bands[i] = min(Self.range.upperBound, max(Self.range.lowerBound, s.bands[i] + (dir == .increment ? 1 : -1)))
                                    s.enabled = true
                                }
                            }
                    }
                }
            }
        }
    }

    private var presets: some View {
        let current = MusicEqualizerPresets.matching(eq.bands)?.id
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(MusicEqualizerPresets.all) { p in
                    let on = current == p.id && eq.enabled
                    Button { commit { $0.apply(p) } } label: {
                        Text(verbatim: p.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .foregroundStyle(on ? ColorTokens.onAccent(accent) : Color.white)
                            .background(on ? accent : Color.white.opacity(0.1), in: LaydioCapsule())
                    }
                    .accessibilityLabel(p.title).accessibilityHint(p.detail)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: current)
    }

    // MARK: geometry

    /// 20 Hz to 20 kHz on a log scale, the same as the curve's samples.
    private func xFor(_ hz: Double, w: CGFloat) -> CGFloat { w * CGFloat(log10(hz / 20) / 3) }
    private func yFor(_ db: Double, h: CGFloat) -> CGFloat {
        let top: CGFloat = 10, bottom: CGFloat = 22
        let f = (Self.range.upperBound - min(Self.range.upperBound, max(Self.range.lowerBound, db))) / (Self.range.upperBound - Self.range.lowerBound)
        return top + (h - top - bottom) * CGFloat(f)
    }
    private func dbFor(y: CGFloat, h: CGFloat) -> Double {
        let top: CGFloat = 10, bottom: CGFloat = 22
        let f = Double(min(1, max(0, (y - top) / max(1, h - top - bottom))))
        return Self.range.upperBound - f * (Self.range.upperBound - Self.range.lowerBound)
    }
    private func nearestBand(x: CGFloat, w: CGFloat) -> Int {
        let centres = MusicEqualizerMath.bandCentres
        return centres.indices.min { abs(xFor(centres[$0], w: w) - x) < abs(xFor(centres[$1], w: w) - x) } ?? 0
    }

    private func commit(_ change: (inout MusicEqualizerSettings) -> Void) {
        var s = eq
        change(&s)
        do { try player.setEqualizer(s); error = nil } catch { self.error = error.localizedDescription }
        draft = nil
    }
}
#endif
