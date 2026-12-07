import SwiftUI

/// What the setup's Listening step stages: how songs join (Automix, crossfade), how Shuffle orders a queue, and the few switches that go with them. Nothing is applied while the
/// person moves about the step; Done applies it, and Skip leaves every setting as it was.
struct LaydioSetupListeningChoices: Equatable {
    var automix = MusicAutomixSettings()
    var shuffleMode: MusicShuffleMode = .defaultMode
    var startShuffled = false
    var keepShuffleOn = false
    var shuffleWholeQueue = true
    var autoplay = true
    var normalise = true
    var crossfadeSeconds: Double = 0

    @MainActor static func current(_ hub: MusicHub) -> Self {
        var c = Self()
        c.automix = hub.library.settings.player.automix
        c.shuffleMode = hub.player.shuffleMode
        c.startShuffled = hub.library.settings.player.startShuffled
        c.keepShuffleOn = hub.library.settings.player.stickyShuffle
        c.shuffleWholeQueue = hub.library.settings.player.shuffleWholeQueue
        c.autoplay = hub.library.settings.endlessPlayback
        c.normalise = hub.library.settings.normalizeVolume
        c.crossfadeSeconds = hub.library.settings.crossfadeSeconds
        return c
    }

    /// Writes each choice through the same calls Settings uses, only where it differs from what is already set.
    @MainActor func apply(to hub: MusicHub) {
        let now = Self.current(hub)
        if automix != now.automix { hub.player.setAutomix(automix) }
        if shuffleMode != now.shuffleMode { hub.player.shuffleMode = shuffleMode }
        if startShuffled != now.startShuffled { hub.library.settings.player.startShuffled = startShuffled }
        if keepShuffleOn != now.keepShuffleOn { hub.library.settings.player.stickyShuffle = keepShuffleOn }
        if shuffleWholeQueue != now.shuffleWholeQueue { hub.library.settings.player.shuffleWholeQueue = shuffleWholeQueue }
        if autoplay != now.autoplay { hub.player.setAutoplay(autoplay) }
        if normalise != now.normalise { hub.library.settings.normalizeVolume = normalise; hub.player.refreshNormalisation() }
        if crossfadeSeconds != now.crossfadeSeconds {
            hub.library.settings.crossfadeSeconds = crossfadeSeconds
            if crossfadeSeconds > 0 { hub.library.settings.player.crossfadeLength = Int(crossfadeSeconds) }
        }
    }
}

/// The Listening step: Automix, Shuffle and the sound of playback, each with a picture of what it does. Words and tones, no outlines.
struct LaydioSetupListening: View {
    @Binding var choices: LaydioSetupListeningChoices
    @Environment(\.laydioAccent) private var envAccent
    private var accent: Color {
        #if os(iOS)
        LaydioSetupInk.signal
        #else
        envAccent
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            automix
            shuffle
            flow
        }
        .animation(.smooth(duration: 0.3), value: choices.automix.enabled)
        .animation(.smooth(duration: 0.3), value: choices.crossfadeSeconds > 0)
    }

    // MARK: Automix

    private var automix: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Automix", "Blends one song into the next on the beat. It works on songs stored on this device, and the analysis never leaves it.")
            switchRow("Turn on Automix", isOn: Binding(get: { choices.automix.enabled }, set: { choices.automix.enabled = $0 }), emphasis: true)
            if choices.automix.enabled {
                words(MusicAutomixStyle.allCases, selection: choices.automix.style, title: { $0.title }) { choices.automix.style = $0 }
                Text(verbatim: Localized.string(choices.automix.style.detail)).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(Localized.string("Strength")).font(.subheadline); Spacer(); Text(verbatim: Localized.string(MusicAutomixSettingsSection.strengthLabel(choices.automix.strength))).font(.subheadline).foregroundStyle(ColorTokens.textSecondary) }
                    Slider(value: Binding(get: { choices.automix.strength }, set: { choices.automix.strength = $0 }), in: 0...1, step: 0.05).tint(accent)
                }
            }
        }
    }

    // MARK: Shuffle

    private var shuffle: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Shuffle", "How the shuffle button orders your music.")
            VStack(spacing: 6) {
                ForEach(MusicShuffleMode.allCases) { m in
                    let on = choices.shuffleMode == m
                    Button { choices.shuffleMode = m; choices.startShuffled = true } label: {
                        HStack(alignment: .center, spacing: 14) {
                            LaydioShuffleGlyph(mode: m, selected: on).frame(width: 96)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: m.title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary)
                                Text(verbatim: m.detail).font(.caption).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? accent : ColorTokens.textTertiary).font(.title3)
                        }
                        .padding(12)
                        .frame(minHeight: MusicTokens.hitTarget)
                        .background(on ? accent.opacity(0.16) : ColorTokens.elevated.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .atlas("control.music.setupShuffleMode")
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
            switchRow("Start new queues shuffled", detail: "Every album, playlist or search begins with Shuffle already on. Choosing a way to shuffle above turns this on.", isOn: $choices.startShuffled)
            switchRow("Keep shuffle on for new queues", detail: "Otherwise an album you open plays in order.", isOn: $choices.keepShuffleOn)
            switchRow("Shuffle the whole queue", detail: "Songs added with Add to Queue are mixed in too. Play Next always stays next.", isOn: $choices.shuffleWholeQueue)
        }
    }

    // MARK: sound and flow

    private var flow: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Playback", "Small things that make a long listen feel right.")
            switchRow("Autoplay", detail: "Keeps similar music coming when the queue runs low.", isOn: $choices.autoplay)
            switchRow("Even out the volume", detail: "Brings songs to the same loudness, so a quiet song is never lost after a loud one.", isOn: $choices.normalise)
            switchRow("Crossfade", detail: choices.automix.enabled ? "Automix already blends songs stored on this device; crossfade covers the rest." : "Songs flow into each other without a gap.",
                      isOn: Binding(get: { choices.crossfadeSeconds > 0 }, set: { choices.crossfadeSeconds = $0 ? 5 : 0 }))
            if choices.crossfadeSeconds > 0 {
                HStack {
                    Text(Localized.string("Length")).font(.subheadline)
                    Slider(value: $choices.crossfadeSeconds, in: 1...10, step: 1).tint(accent)
                    Text(verbatim: "\(Int(choices.crossfadeSeconds)) s").font(.subheadline.monospacedDigit()).foregroundStyle(ColorTokens.textSecondary).frame(minWidth: 36, alignment: .trailing)
                }
            }
            Text(Localized.string("Everything here can be changed any time in Settings.")).font(.footnote).foregroundStyle(ColorTokens.textTertiary)
        }
    }

    // MARK: pieces

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: Localized.string(title)).font(.system(.title3, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text(verbatim: Localized.string(detail)).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func switchRow(_ title: String, detail: String? = nil, isOn: Binding<Bool>, emphasis: Bool = false) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Localized.string(title)).font(emphasis ? .system(.body, weight: .semibold) : .body)
                if let detail { Text(verbatim: Localized.string(detail)).font(.footnote).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .tint(accent)
        .frame(minHeight: MusicTokens.hitTarget)
        .sensoryFeedback(.selection, trigger: isOn.wrappedValue)
    }

    /// A few choices as words, the chosen one in the primary colour with a short accent underline.
    private func words<V: Hashable>(_ items: [V], selection: V, title: @escaping (V) -> String, select: @escaping (V) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 18) {
                ForEach(items, id: \.self) { item in
                    let on = item == selection
                    Button { select(item) } label: {
                        Text(verbatim: Localized.string(title(item))).font(.system(.subheadline, weight: on ? .semibold : .regular)).lineLimit(1)
                            .foregroundStyle(on ? ColorTokens.textPrimary : ColorTokens.textSecondary)
                            .frame(minHeight: MusicTokens.hitTarget)
                            .overlay(alignment: .bottom) { Capsule().fill(on ? accent : .clear).frame(height: 2) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
