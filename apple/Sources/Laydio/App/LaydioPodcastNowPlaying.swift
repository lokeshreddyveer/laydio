#if os(iOS)
import SwiftUI

/// A podcast's full screen: its own composition, not the song screen. The episode's cover and colours, the episode and its show, the place with the
/// chapter when the feed gives chapters, skip by the show's intervals, previous and next episode within the show or Up Next, speed, sleep timer, the audio
/// route, chapters, Up Next and the episode's notes. No lyrics, no crossfade, no shuffle: none of them mean anything for speech.
struct LaydioPodcastNowPlayingScreen: View {
    let podcasts: PodcastsHub
    @State private var palette = MusicArtworkPalette.neutral
    @State private var sheet: Sheet?
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    enum Sheet: String, Identifiable { case chapters, upNext, notes; var id: String { rawValue } }

    private var player: PodcastPlayer { podcasts.player }

    var body: some View {
        if let c = player.current {
            GeometryReader { g in
                let wide = g.size.width > 820 && g.size.width > g.size.height
                ZStack {
                    LaydioPlainAtmosphere(palette: palette, increasedContrast: contrast == .increased)
                    if !reduceTransparency {
                        ArtworkImage(url: c.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill", showsPlaceholder: false)
                            .blur(radius: 80).scaleEffect(1.4).opacity(0.3).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                    }
                    VStack(spacing: 0) {
                        topBar(c)
                        if wide {
                            HStack(spacing: 48) {
                                art(c, side: min(g.size.height * 0.62, g.size.width * 0.38))
                                VStack(spacing: 22) { titles(c); scrubber; transport; tools }.frame(maxWidth: 520)
                            }
                            .frame(maxHeight: .infinity)
                            .padding(.horizontal, 40)
                        } else {
                            Spacer(minLength: 8)
                            art(c, side: min(g.size.width - 56, g.size.height * 0.4, 400))
                            Spacer(minLength: 16)
                            VStack(spacing: 18) { titles(c); scrubber; transport; tools }
                                .frame(maxWidth: 560)
                                .padding(.horizontal, 28)
                            Spacer(minLength: 18)
                        }
                    }
                }
            }
            .preferredColorScheme(.dark)
            .environment(\.laydioAccent, palette.accent.color)
            .task(id: c.artwork) { await loadPalette(c.artwork) }
            .sheet(item: $sheet) { s in sheetView(s) }
            .accessibilityAction(.escape) { player.panelOpen = false }
        }
    }

    // MARK: pieces

    private func topBar(_ c: PodcastEpisodeRef) -> some View {
        HStack(spacing: 8) {
            Button { player.panelOpen = false } label: {
                Image(systemName: "chevron.down").font(.body.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Color.white.opacity(0.85))
            .accessibilityLabel(Localized.string("Close Now Playing"))
            Spacer(minLength: 0)
            VStack(spacing: 1) {
                Text(Localized.string("Podcast")).font(.caption2.weight(.heavy)).textCase(.uppercase).tracking(1.1).foregroundStyle(Color.white.opacity(0.55))
                Text(verbatim: c.showTitle).font(.footnote.weight(.semibold)).foregroundStyle(Color.white.opacity(0.9)).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Menu {
                Button(Localized.string("Go to Show"), systemImage: "mic") { goToShow(c) }
                Button(Localized.string("Episode Notes"), systemImage: "text.alignleft") { sheet = .notes }
                let played = podcasts.library.progress(of: c)?.played ?? false
                Button(played ? Localized.string("Mark as Unplayed") : Localized.string("Mark as Played"), systemImage: "checkmark.circle") { podcasts.library.markPlayed(c, !played) }
                Button(Localized.string("Play from Beginning"), systemImage: "backward.end.fill") { player.play(c, fromStart: true) }
                ShareLink(item: c.audioURL, subject: Text(verbatim: c.title)) { Label(Localized.string("Share Episode"), systemImage: "square.and.arrow.up") }
                Divider()
                Button(Localized.string("Close Episode"), systemImage: "xmark", role: .destructive) { player.panelOpen = false; player.close() }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .foregroundStyle(Color.white.opacity(0.85))
            .accessibilityLabel(Localized.string("More"))
        }
        .padding(.horizontal, 12).frame(height: 52)
    }

    private func art(_ c: PodcastEpisodeRef, side: CGFloat) -> some View {
        ArtworkImage(url: c.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
            .frame(width: max(120, side), height: max(120, side))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: Color.black.opacity(0.5), radius: 28, y: 16)
            .scaleEffect(player.isPlaying || reduceMotion ? 1 : 0.92)
            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.8), value: player.isPlaying)
            .accessibilityHidden(true)
    }

    private func titles(_ c: PodcastEpisodeRef) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let d = LaydioEpisodeWords.date(c.published) {
                    Text(verbatim: d).font(.caption.weight(.semibold)).foregroundStyle(Color.white.opacity(0.6)).textCase(.uppercase)
                }
                if player.isOffline {
                    Label(Localized.string("Downloaded"), systemImage: "arrow.down.circle.fill").labelStyle(.iconOnly).font(.caption).foregroundStyle(Color.white.opacity(0.6))
                        .accessibilityLabel(Localized.string("Playing the downloaded copy"))
                }
            }
            Text(verbatim: c.title).font(.system(.title2, weight: .bold)).foregroundStyle(.white).lineLimit(3).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Button { goToShow(c) } label: { Text(verbatim: c.showTitle).font(.body.weight(.medium)).foregroundStyle(palette.accent.color).lineLimit(1) }
                .buttonStyle(.plain)
                .accessibilityHint(Localized.string("Opens the show"))
            if player.failed {
                Label(Localized.string("This episode couldn't be played. Check your connection, then Try Again."), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(ColorTokens.warning).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scrubber: some View { LaydioPodcastScrubber(player: player) }

    private var transport: some View {
        let c = player.current
        let back = c.map { podcasts.library.skipBack(for: $0.feedURL) } ?? 15
        let fwd = c.map { podcasts.library.skipForward(for: $0.feedURL) } ?? 30
        return HStack(spacing: 0) {
            small("backward.end.fill", Localized.string("Previous Episode or Restart")) { player.previous() }
            Spacer(minLength: 0)
            big(LaydioPodcastSkip.symbol(forward: false, seconds: back), Localized.string("Skip back %@ seconds", "\(back)")) { player.skipBack() }
            Spacer(minLength: 0)
            Button { player.toggle() } label: {
                ZStack {
                    Circle().fill(Color.white).frame(width: 78, height: 78)
                    Image(systemName: player.failed ? "arrow.clockwise" : (player.isPlaying ? "pause.fill" : "play.fill"))
                        .font(.system(size: 30, weight: .bold)).foregroundStyle(.black).contentTransition(.symbolEffect(.replace))
                }
            }
            .buttonStyle(LaydioPressStyle())
            .keyboardShortcut(.space, modifiers: [])
            .accessibilityLabel(player.failed ? Localized.string("Try Again") : (player.isPlaying ? MusicA11yLabels.pause : MusicA11yLabels.play))
            .sensoryFeedback(.impact(weight: .medium), trigger: player.isPlaying)
            Spacer(minLength: 0)
            big(LaydioPodcastSkip.symbol(forward: true, seconds: fwd), Localized.string("Skip forward %@ seconds", "\(fwd)")) { player.skipForward() }
            Spacer(minLength: 0)
            small("forward.end.fill", Localized.string("Next Episode")) { player.next() }.disabled(!player.hasNext).opacity(player.hasNext ? 1 : 0.35)
        }
        .foregroundStyle(.white)
    }

    private func big(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).frame(width: 60, height: 60).contentShape(Rectangle()) }
            .buttonStyle(LaydioPressStyle()).accessibilityLabel(label)
    }

    private func small(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.laydio(20, weight: .semibold)).frame(width: 48, height: 48).contentShape(Rectangle()) }
            .buttonStyle(LaydioPressStyle()).accessibilityLabel(label).foregroundStyle(Color.white.opacity(0.8))
    }

    private var tools: some View {
        HStack(spacing: 0) {
            Menu {
                Picker(Localized.string("Speed"), selection: Binding(get: { player.speed }, set: { player.setSpeed($0) })) {
                    ForEach(PodcastLibrary.speeds, id: \.self) { Text(verbatim: PodcastTime.speed($0)).tag($0) }
                }
            } label: {
                Text(verbatim: PodcastTime.speed(player.speed)).font(.subheadline.weight(.bold)).monospacedDigit().frame(minWidth: 52, minHeight: 44)
            }
            .accessibilityLabel(Localized.string("Playback speed")).accessibilityValue(PodcastTime.speed(player.speed))
            Spacer(minLength: 0)
            Menu {
                Button(Localized.string("Off")) { player.setSleep(.off) }
                ForEach([5, 10, 15, 30, 45, 60], id: \.self) { m in Button(Localized.string("%@ minutes", "\(m)")) { player.setSleep(.minutes(m)) } }
                Button(Localized.string("End of Episode")) { player.setSleep(.endOfEpisode) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: player.sleep == .off ? "moon.zzz" : "moon.zzz.fill")
                    if let d = player.sleepDeadline { Text(d, style: .timer).font(.caption.weight(.semibold)).monospacedDigit() }
                    else if player.sleep == .endOfEpisode { Text(Localized.string("End")).font(.caption.weight(.semibold)) }
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            .foregroundStyle(player.sleep == .off ? Color.white.opacity(0.8) : palette.accent.color)
            .accessibilityLabel(Localized.string("Sleep Timer"))
            .accessibilityValue(player.sleepDeadline.map { Text($0, style: .timer) } ?? (player.sleep == .endOfEpisode ? Text(Localized.string("End of Episode")) : Text(Localized.string("Off"))))
            Spacer(minLength: 0)
            LaydioRoutePicker().frame(width: 44, height: 44).accessibilityLabel(Localized.string("Audio output"))
            Spacer(minLength: 0)
            if !player.chapters.isEmpty {
                toolButton("list.bullet.rectangle", Localized.string("Chapters")) { sheet = .chapters }
                Spacer(minLength: 0)
            }
            toolButton("text.line.first.and.arrowtriangle.forward", Localized.string("Up Next")) { sheet = .upNext }
                .overlay(alignment: .topTrailing) {
                    if !podcasts.library.queue.isEmpty {
                        Text(verbatim: "\(podcasts.library.queue.count)").font(.caption2.weight(.heavy)).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(palette.accent.color, in: Capsule()).foregroundStyle(.black).offset(x: 4, y: 2)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityValue(podcasts.library.queue.isEmpty ? Text(verbatim: "") : Text(verbatim: podcasts.library.queue.count.formatted()))
        }
        .foregroundStyle(Color.white.opacity(0.8))
    }

    private func toolButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    @ViewBuilder private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .chapters:
            NavigationStack {
                List(player.chapters) { ch in
                    Button { player.playChapter(ch) } label: {
                        HStack {
                            Text(verbatim: ch.title).foregroundStyle(player.currentChapter == ch ? ColorTokens.accent : ColorTokens.textPrimary)
                            Spacer()
                            Text(verbatim: PodcastTime.clock(ch.start)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationTitle(Localized.string("Chapters")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { sheet = nil } } }
            }
            .presentationDetents([.medium, .large])
        case .upNext:
            NavigationStack { LaydioPodcastUpNextPage(podcasts: podcasts)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { sheet = nil } } } }
            .presentationDetents([.medium, .large])
        case .notes:
            if let c = player.current { LaydioEpisodeDetailsSheet(podcasts: podcasts, ref: c) }
        }
    }

    private func goToShow(_ c: PodcastEpisodeRef) {
        player.panelOpen = false
        podcasts.nav.select(.discover)
        podcasts.open(PodcastSubscription(feedURL: c.feedURL, title: c.showTitle, author: "", artwork: c.artwork))
        MusicHub.shared.nav.select(.podcasts)
    }

    private func loadPalette(_ url: URL?) async {
        guard let a = url?.absoluteString else { palette = .neutral; return }
        if let known = MusicArtworkPaletteMemory.shared.get(a) { palette = known; return }
        let p = await MusicArtworkPaletteCache.shared.palette(for: a)
        guard !Task.isCancelled else { return }
        if reduceMotion { palette = p ?? .neutral } else { withAnimation(.easeInOut(duration: 0.6)) { palette = p ?? .neutral } }
    }
}

/// The place in the episode: the chapter on top when there are chapters, a bar that seeks once on release, elapsed and time left. Its own view: the
/// half-second position updates redraw only this.
struct LaydioPodcastScrubber: View {
    let player: PodcastPlayer
    @State private var dragging: Double?
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        let d = player.duration
        let pos = dragging.map { $0 * d } ?? player.position
        let f = d > 0 ? min(1, max(0, pos / d)) : 0
        VStack(spacing: 6) {
            if let ch = player.currentChapter {
                Text(verbatim: ch.title).font(.footnote.weight(.semibold)).foregroundStyle(Color.white.opacity(0.75)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(Color.white.opacity(0.9)).frame(width: g.size.width * f)
                    ForEach(player.chapters.dropFirst()) { ch in
                        if d > 0 { Rectangle().fill(Color.black.opacity(0.5)).frame(width: 2).offset(x: g.size.width * ch.start / d) }
                    }
                }
                .frame(height: dragging != nil ? 10 : 6).frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in dragging = min(1, max(0, v.location.x / max(1, g.size.width))) }
                    .onEnded { v in
                        let r = min(1, max(0, v.location.x / max(1, g.size.width)))
                        dragging = nil
                        if d > 0 { player.seek(to: r * d) }
                    })
                .animation(.easeOut(duration: 0.15), value: dragging != nil)
            }
            .frame(height: 28)
            .disabled(d <= 0)
            HStack {
                Text(verbatim: PodcastTime.clock(pos)).monospacedDigit()
                Spacer()
                Text(verbatim: d > 0 ? "-" + PodcastTime.clock(max(0, d - pos)) : "--:--").monospacedDigit()
            }
            .font(.caption.weight(.semibold)).foregroundStyle(Color.white.opacity(0.6))
        }
        .accessibilityElement()
        .accessibilityLabel(Localized.string("Position"))
        .accessibilityValue(d > 0 ? Localized.string("%@ of %@", PodcastTime.clock(player.position), PodcastTime.clock(d)) : PodcastTime.clock(player.position))
        .accessibilityAdjustableAction { dir in dir == .increment ? player.skipForward() : player.skipBack() }
    }
}
#endif
