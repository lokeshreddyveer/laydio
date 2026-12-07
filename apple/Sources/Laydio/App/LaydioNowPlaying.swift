#if os(iOS)
import SwiftUI
import AVKit

/// What fills Now Playing's main area: the artwork, the lyrics, or the queue.
enum LaydioNowPlayingMode: String, Sendable { case artwork, lyrics, queue }

/// Facts under the title, only from what the song's source sent (nothing inferred): who composed it and which film it belongs to.
enum LaydioNowPlayingFacts {
    /// Composers and music directors, at most two, in the source's order.
    static func composers(_ t: MusicTrack) -> [MusicCredit] {
        var seen = Set<String>(), out: [MusicCredit] = []
        for c in t.credits ?? [] where c.role == .composer || c.role == .music {
            let k = MusicText.normalize(c.name)
            if !k.isEmpty, seen.insert(k).inserted { out.append(c) }
            if out.count == 2 { break }
        }
        return out
    }
    static func film(_ t: MusicTrack) -> String? {
        guard let f = t.hints?.film?.trimmingCharacters(in: .whitespaces), !f.isEmpty else { return nil }
        return f
    }
}

/// How the screen is composed for its size: one column (phone portrait, iPad portrait, narrow Split View), artwork and controls beside lyrics or the
/// queue (wide iPad, Stage Manager windows), or the phone turned sideways.
struct LaydioNowPlayingShape: Equatable {
    enum Kind { case stacked, sideBySide, landscapePhone }
    let kind: Kind
    let margin: CGFloat
    /// The widest the controls column may be (iPad portrait never stretches the iPhone layout edge to edge).
    let columnWidth: CGFloat

    init(size: CGSize) {
        if size.width > size.height, size.height < 500 {
            kind = .landscapePhone; margin = 28; columnWidth = min(440, size.width * 0.5)
        } else if size.width >= 900, size.width > size.height * 1.1 {
            kind = .sideBySide; margin = 48; columnWidth = min(500, size.width * 0.42)
        } else {
            kind = .stacked; margin = size.width > 600 ? 56 : 24; columnWidth = min(560, size.width - (size.width > 600 ? 112 : 48))
        }
    }
}

/// Now Playing on iPhone and iPad. One player for every surface: everything here reads `hub.player` and nothing builds its own.
/// - Artwork first on a near-black ground lit by the cover's own colours (worked out once per cover, off the main thread).
/// - Progress and the transport are separate views, so the 4 Hz position updates redraw only the progress line and the times.
/// - Lyrics and the queue take the artwork's place on a phone; on a wide iPad they sit beside the artwork and controls.
/// - Presented full screen with the system zoom from the mini player's artwork; swipe down to close.
struct LaydioNowPlayingScreen: View {
    @Bindable var hub: MusicHub
    @State private var mode: LaydioNowPlayingMode = .artwork
    @State private var sound = false
    @State private var panel: MusicPanel?
    @State private var coverPalette = MusicArtworkPalette.neutral
    @AppStorage(LaydioNowPlayingTheme.defaultsKey) private var themeRaw = LaydioNowPlayingTheme.cover.rawValue
    @State private var paletteFor: String?
    /// The wide layout's side panel, remembered: the person who reads lyrics beside the cover gets lyrics again next time.
    @AppStorage("laydio.nowPlaying.side") private var sideRaw = LaydioNowPlayingMode.lyrics.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    private var theme: LaydioNowPlayingTheme { LaydioNowPlayingTheme(rawValue: themeRaw) ?? .cover }
    private var palette: MusicArtworkPalette { theme.palette(from: coverPalette) }
    private var player: MusicPlayer { hub.player }
    private var locked: Bool { hub.room.controlsLocked }

    var body: some View {
        if let t = player.current {
            GeometryReader { g in
                let shape = LaydioNowPlayingShape(size: g.size)
                ZStack {
                    LaydioNowPlayingAtmosphere(track: t, palette: palette, increasedContrast: contrast == .increased, showsCover: theme.showsCover)
                    switch shape.kind {
                    case .stacked: stacked(t, g: g, shape: shape)
                    case .sideBySide: sideBySide(t, g: g, shape: shape)
                    case .landscapePhone: landscape(t, g: g, shape: shape)
                    }
                }
                .onAppear {
                    #if DEBUG
                    if let m = ProcessInfo.processInfo.environment["LAYDIO_NP_MODE"], let v = LaydioNowPlayingMode(rawValue: m) { mode = v }
                    #endif
                    if shape.kind == .sideBySide, mode == .artwork, let m = LaydioNowPlayingMode(rawValue: sideRaw), m != .artwork { mode = m }
                }
            }
            .environment(\.laydioAccent, palette.accent.color)
            .preferredColorScheme(.dark)
            .task(id: coverAddress(t)) { await loadPalette(t) }
            .sheet(isPresented: $sound) { LaydioSoundSheet(hub: hub) }
            .sensoryFeedback(.selection, trigger: mode)
            .background { keyboardShortcuts }
            .accessibilityAction(.escape) { close() }
        }
    }

    // MARK: layouts

    @ViewBuilder private func stacked(_ t: MusicTrack, g: GeometryProxy, shape: LaydioNowPlayingShape) -> some View {
        VStack(spacing: 0) {
            topBar(t)
            if mode == .artwork {
                albumPill(t).padding(.top, 2)
                LaydioNowPlayingArtwork(hub: hub, track: t, palette: palette)
                    .padding(.horizontal, shape.margin)
                    .frame(maxWidth: shape.columnWidth + shape.margin * 2, maxHeight: .infinity)
                    .padding(.vertical, 8)
                VStack(alignment: .leading, spacing: 18) {
                    titleBlock(t, large: true)
                    LaydioNowPlayingProgress(player: player, accent: palette.accent.color, locked: locked)
                    LaydioNowPlayingTransport(hub: hub, accent: palette.accent.color)
                    if g.size.height > 760 && !typeSize.isAccessibilitySize { LaydioNowPlayingVolume(player: player) }
                    bottomRow
                }
                .frame(maxWidth: shape.columnWidth)
                .padding(.horizontal, shape.margin)
                .padding(.bottom, g.safeAreaInsets.bottom > 0 ? 4 : 16)
            } else {
                compactHeader(t).frame(maxWidth: shape.columnWidth).padding(.horizontal, shape.margin)
                sidePanel(mode).frame(maxWidth: shape.columnWidth + 40, maxHeight: .infinity).padding(.horizontal, shape.margin - 12)
                VStack(alignment: .leading, spacing: 14) {
                    LaydioNowPlayingProgress(player: player, accent: palette.accent.color, locked: locked)
                    LaydioNowPlayingTransport(hub: hub, accent: palette.accent.color, compact: true)
                    bottomRow
                }
                .frame(maxWidth: shape.columnWidth)
                .padding(.horizontal, shape.margin)
                .padding(.bottom, g.safeAreaInsets.bottom > 0 ? 4 : 16)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func sideBySide(_ t: MusicTrack, g: GeometryProxy, shape: LaydioNowPlayingShape) -> some View {
        let showsSide = mode != .artwork
        HStack(alignment: .center, spacing: shape.margin) {
            VStack(alignment: .leading, spacing: 20) {
                topBar(t).padding(.horizontal, -12)
                albumPill(t).frame(maxWidth: .infinity)
                LaydioNowPlayingArtwork(hub: hub, track: t, palette: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                titleBlock(t, large: true)
                LaydioNowPlayingProgress(player: player, accent: palette.accent.color, locked: locked)
                LaydioNowPlayingTransport(hub: hub, accent: palette.accent.color)
                LaydioNowPlayingVolume(player: player)
                bottomRow
            }
            .frame(width: shape.columnWidth)
            .padding(.bottom, 20)
            if showsSide {
                sidePanel(mode)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 24)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, shape.margin)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.9), value: showsSide)
        .onChange(of: mode) { _, m in if m != .artwork { sideRaw = m.rawValue } }
    }

    @ViewBuilder private func landscape(_ t: MusicTrack, g: GeometryProxy, shape: LaydioNowPlayingShape) -> some View {
        HStack(spacing: shape.margin) {
            Group {
                if mode == .artwork {
                    LaydioNowPlayingArtwork(hub: hub, track: t, palette: palette)
                } else {
                    sidePanel(mode)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 12) {
                topBar(t).padding(.horizontal, -12)
                Spacer(minLength: 0)
                titleBlock(t, large: false)
                LaydioNowPlayingProgress(player: player, accent: palette.accent.color, locked: locked)
                LaydioNowPlayingTransport(hub: hub, accent: palette.accent.color, compact: true)
                bottomRow
            }
            .frame(width: shape.columnWidth)
            .padding(.vertical, 8)
        }
        .padding(.horizontal, shape.margin)
    }

    // MARK: pieces

    /// Close on the left, where the music is playing from in the middle.
    private func topBar(_ t: MusicTrack) -> some View {
        HStack(spacing: 8) {
            Button { close() } label: {
                Image(systemName: "chevron.down").font(.body.weight(.bold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Color.white.opacity(0.85))
            .accessibilityLabel(Localized.string("Close Now Playing"))
            Spacer(minLength: 0)
            if let from = player.sourceName, !from.isEmpty {
                VStack(spacing: 1) {
                    Text(Localized.string("Playing from")).font(.caption2.weight(.heavy)).textCase(.uppercase).tracking(1.1)
                        .foregroundStyle(Color.white.opacity(0.55))
                    Text(verbatim: from).font(.footnote.weight(.semibold)).foregroundStyle(Color.white.opacity(0.9)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
            moreMenu(t)
                .frame(width: 44, height: 44)
                .foregroundStyle(Color.white.opacity(0.85))
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
    }

    /// The three dots: everything about this song first (queue, radio, go to album and artist, like, playlist, download), then the player's own options.
    private func moreMenu(_ t: MusicTrack) -> some View {
        Menu {
            MusicTrackMenuContent(track: t, hub: hub)
            Divider()
            Menu { MusicShuffleMenuContent(hub: hub) } label: { Label(Localized.string("Shuffle"), systemImage: "shuffle") }
            Menu { MusicSleepItems(hub: hub) } label: { Label(Localized.string("Sleep Timer"), systemImage: "moon.zzz") }
            Button { sound = true } label: { Label(Localized.string("Sound and effects"), systemImage: "slider.vertical.3") }
            Menu {
                Picker(Localized.string("Theme"), selection: $themeRaw) {
                    ForEach(LaydioNowPlayingTheme.allCases) { th in Label(th.title, systemImage: th.symbol).tag(th.rawValue) }
                }
            } label: { Label(Localized.string("Now Playing look"), systemImage: "paintpalette") }
            Menu {
                ForEach(LaydioTheme.Group.allCases, id: \.self) { g in
                    Section(Localized.string(g.rawValue)) {
                        ForEach(LaydioTheme.allCases.filter { $0.group == g }) { th in
                            Button { AppSettings.shared.theme = th } label: { Label(th.title, systemImage: AppSettings.shared.theme == th ? "checkmark.circle.fill" : "circle") }
                        }
                    }
                }
            } label: { Label(Localized.string("App theme"), systemImage: "swatchpalette") }
            Divider()
            Button { hub.chooseAudioSource(for: t) } label: { Label(Localized.string("Choose Another Audio Source…"), systemImage: "waveform.badge.magnifyingglass") }
            Button(role: .destructive) { MusicBarActions.stopPlayback(hub); close() } label: { Label(Localized.string("Stop playback"), systemImage: "stop.fill") }
                .disabled(locked)
        } label: {
            Image(systemName: "ellipsis").font(.body.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .accessibilityLabel(Localized.string("More player actions"))
    }

    /// A small pill above the cover that opens the album (or the film it is from): the page most people want next, one tap from the cover.
    @ViewBuilder private func albumPill(_ t: MusicTrack) -> some View {
        let film = LaydioNowPlayingFacts.film(t)
        if t.album != nil || film != nil {
            Button {
                // A film song opens the song's page, which carries its soundtrack; the provider's own album can be a compilation or a mixtape.
                if film != nil { hub.expandedPlayer = false; hub.open(MusicEntityID.provisional(kind: .recording, providerUID: t.uid)) }
                else if let a = t.album { go(.album(MusicLinks.album(a, providerID: t.providerID))) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: film != nil ? "film" : "square.stack").font(.caption.weight(.bold)).accessibilityHidden(true)
                    Text(verbatim: film ?? t.album?.title ?? "").font(.footnote.weight(.semibold)).lineLimit(1)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).opacity(0.6).accessibilityHidden(true)
                }
                .foregroundStyle(Color.white.opacity(0.9))
                .padding(.horizontal, 14).frame(minHeight: 36)
                .background(Color.white.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 300)
            .accessibilityLabel(film != nil ? Localized.string("From the film %@", film ?? "") : Localized.string("Album %@", t.album?.title ?? ""))
            .accessibilityHint(film != nil ? Localized.string("Opens the song and its soundtrack") : Localized.string("Opens the album"))
        }
    }

    /// Title, the artists (each opens its page), the composer and the film or album when the source named them, and the heart.
    @ViewBuilder private func titleBlock(_ t: MusicTrack, large: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: t.title)
                    .font(large ? .title2.weight(.heavy) : .title3.weight(.heavy))
                    .foregroundStyle(Color.white)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                    .accessibilityAddTraits(.isHeader)
                artistLine(t)
                factsLine(t)
            }
            Spacer(minLength: 0)
            likeButton(t)
        }
    }

    @ViewBuilder private func artistLine(_ t: MusicTrack) -> some View {
        let artists = t.artists.filter { !MusicArtistFiller.isFiller($0.name) && !$0.isUploaderChannel(of: t) }
        let line = Text(verbatim: t.displayArtistLine).font(.body.weight(.medium)).foregroundStyle(Color.white.opacity(0.72)).lineLimit(1)
        if artists.count > 1 {
            Menu {
                ForEach(artists, id: \.self) { a in Button(a.name) { go(.artist(MusicLinks.artist(a, providerID: t.providerID))) } }
            } label: { line }
            .accessibilityHint(Localized.string("Opens an artist's page"))
        } else if let a = artists.first {
            Button { go(.artist(MusicLinks.artist(a, providerID: t.providerID))) } label: { line }
                .buttonStyle(.plain).accessibilityHint(Localized.string("Opens the artist's page"))
        } else {
            line
        }
    }

    @ViewBuilder private func factsLine(_ t: MusicTrack) -> some View {
        let composers = LaydioNowPlayingFacts.composers(t)
        let film = LaydioNowPlayingFacts.film(t)
        if !composers.isEmpty || (film != nil && t.album == nil) {
            HStack(spacing: 6) {
                ForEach(Array(composers.enumerated()), id: \.offset) { i, c in
                    Button { go(.artist(MusicArtist(id: c.providerArtistID ?? "", providerID: t.providerID, name: c.name))) } label: {
                        Label { Text(verbatim: c.name).lineLimit(1) } icon: { Image(systemName: "music.quarternote.3") }
                            .labelStyle(LaydioFactLabelStyle(showsIcon: i == 0))
                    }
                    .accessibilityLabel(Localized.string("Music by %@", c.name))
                }
                if !composers.isEmpty, film != nil, t.album == nil { Text(verbatim: "·").accessibilityHidden(true) }
                if t.album == nil, let film {
                    Label { Text(verbatim: film).lineLimit(1) } icon: { Image(systemName: "film") }.labelStyle(LaydioFactLabelStyle(showsIcon: true))
                        .accessibilityLabel(Localized.string("From the film %@", film))
                }
            }
            .buttonStyle(.plain)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.white.opacity(0.55))
            .lineLimit(1)
        }
    }

    private func likeButton(_ t: MusicTrack) -> some View {
        let liked = hub.library.isLiked(t)
        return Button { hub.library.toggleLike(t) } label: {
            Image(systemName: liked ? "heart.fill" : "heart").font(.title3.weight(.bold))
                .foregroundStyle(liked ? palette.accent.color : Color.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.1), in: LaydioIconShape())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: liked)
        .accessibilityLabel(liked ? Localized.string("Remove from Favorites") : Localized.string("Add to Favorites"))
    }

    /// In lyrics or queue mode on a phone: a small cover with the title, so the song is still named while the big cover is away.
    private func compactHeader(_ t: MusicTrack) -> some View {
        HStack(spacing: 12) {
            Button { setMode(.artwork) } label: {
                MusicCoverImage(thumbs: t.thumbnails, size: 52, corner: 8, pixelHint: 156).artwork(of: .derive(t))
            }
            .buttonStyle(.plain).accessibilityLabel(Localized.string("Show artwork"))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: t.title).font(.headline.weight(.heavy)).foregroundStyle(Color.white).lineLimit(1)
                Text(verbatim: t.displayArtistLine).font(.subheadline).foregroundStyle(Color.white.opacity(0.65)).lineLimit(1)
            }
            Spacer(minLength: 0)
            likeButton(t)
        }
        .padding(10)
        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private func sidePanel(_ m: LaydioNowPlayingMode) -> some View {
        switch m {
        case .lyrics:
            MusicLyricsPanel(hub: hub, style: .panel, ink: .white)
                .transition(.opacity)
        case .queue:
            LaydioTouchQueue(hub: hub, accent: palette.accent.color)
                .transition(.opacity)
        case .artwork:
            EmptyView()
        }
    }

    /// Lyrics, sound, the audio route, and the queue.
    private var bottomRow: some View {
        HStack {
            modeToggle(.lyrics, symbol: "quote.bubble", label: Localized.string("Lyrics"))
            Spacer()
            if mode == .queue { autoplayButton } else { soundButton }
            Spacer()
            LaydioRoutePicker().frame(width: 44, height: 44).accessibilityLabel(Localized.string("Audio output"))
            Spacer()
            modeToggle(.queue, symbol: "list.bullet", label: Localized.string("Queue"))
        }
        .padding(.horizontal, 8)
    }

    /// In the queue view the second button is Autoplay (the wand): on, the queue keeps filling with similar songs when it runs low.
    private var autoplayButton: some View {
        let on = hub.library.settings.endlessPlayback
        return Button { player.setAutoplay(!on) } label: {
            Image(systemName: on ? "wand.and.stars" : "wand.and.stars.inverse").font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .overlay(alignment: .bottom) { if on { Circle().fill(palette.accent.color).frame(width: 5, height: 5).offset(y: 2) } }
        }
        .buttonStyle(.plain).foregroundStyle(on ? palette.accent.color : Color.white.opacity(0.75))
        .disabled(locked)
        .accessibilityLabel(Localized.string("Autoplay"))
        .accessibilityValue(on ? Localized.string("On") : Localized.string("Off"))
    }

    private var soundButton: some View {
        let on = player.effects.isActive || player.equalizer.enabled
        return Button { sound = true } label: {
            Image(systemName: "slider.vertical.3").font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .overlay(alignment: .bottom) { if on { Circle().fill(palette.accent.color).frame(width: 5, height: 5).offset(y: 2) } }
        }
        .buttonStyle(.plain).foregroundStyle(on ? palette.accent.color : Color.white.opacity(0.75))
        .accessibilityLabel(Localized.string("Sound and effects"))
        .accessibilityValue(on ? Localized.string("On") : Localized.string("Off"))
    }

    private func modeToggle(_ m: LaydioNowPlayingMode, symbol: String, label: String) -> some View {
        let on = mode == m
        return Button { setMode(on ? .artwork : m) } label: {
            Image(systemName: on ? (m == .queue ? "list.bullet.circle.fill" : symbol + ".fill") : symbol).font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(on ? Color.white.opacity(0.16) : .clear, in: LaydioIconShape())
        }
        .buttonStyle(.plain).foregroundStyle(on ? Color.white : Color.white.opacity(0.75))
        .accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func setMode(_ m: LaydioNowPlayingMode) {
        if reduceMotion { mode = m } else { withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { mode = m } }
    }

    private func close() { hub.expandedPlayer = false }

    /// Opens a page from Now Playing: the player closes and the page opens in the current tab; playback is untouched.
    private func go(_ r: MusicRoute) {
        hub.expandedPlayer = false
        hub.open(r)
    }

    /// Hardware keyboard: Space plays or pauses, ⌘← and ⌘→ change song, ⌘L lyrics, ⌘U the queue (the Mac's own keys), Escape closes.
    private var keyboardShortcuts: some View {
        Group {
            Button("") { player.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("") { player.previous() }.keyboardShortcut(.leftArrow, modifiers: .command)
            Button("") { player.next() }.keyboardShortcut(.rightArrow, modifiers: .command)
            Button("") { setMode(mode == .lyrics ? .artwork : .lyrics) }.keyboardShortcut("l", modifiers: .command)
            Button("") { setMode(mode == .queue ? .artwork : .queue) }.keyboardShortcut("u", modifiers: .command)
        }
        .disabled(locked)
        .overlay { Button("") { close() }.keyboardShortcut(.cancelAction) } // closing is never locked
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    // MARK: palette

    private func coverAddress(_ t: MusicTrack) -> String { MusicArtworkService.pickThumbnail(t.thumbnails, neededPixels: 64) ?? "" }

    private func loadPalette(_ t: MusicTrack) async {
        let address = coverAddress(t)
        guard paletteFor != address else { return }
        if address.isEmpty { set(.neutral, for: address); return }
        if let known = MusicArtworkPaletteMemory.shared.get(address) { set(known, for: address); return }
        let p = await MusicArtworkPaletteCache.shared.palette(for: address)
        guard !Task.isCancelled, player.current?.uid == t.uid else { return }
        set(p ?? .neutral, for: address)
    }

    private func set(_ p: MusicArtworkPalette, for address: String) {
        paletteFor = address
        if reduceMotion { coverPalette = p } else { withAnimation(.easeInOut(duration: 0.6)) { coverPalette = p } }
    }
}

/// The small label beside a fact (composer, film): the icon only on the first, so the line reads as one sentence.
private struct LaydioFactLabelStyle: LabelStyle {
    let showsIcon: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            if showsIcon { configuration.icon.font(.caption2.weight(.bold)) }
            configuration.title
        }
    }
}

// MARK: - atmosphere

extension MusicArtworkPalette.RGB {
    var color: Color { Color(red: r, green: g, blue: b) }
}

/// The ground: near black, washed from the top with the cover's colour and lit from below by its second colour, with one soft copy of the cover.
/// Everything is static per song (gradients and a single blur that is redrawn only when the cover changes); Reduce Transparency drops the blur.
struct LaydioNowPlayingAtmosphere: View {
    let track: MusicTrack
    let palette: MusicArtworkPalette
    var increasedContrast = false
    var showsCover = true

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.035, blue: 0.04)
            LinearGradient(stops: [.init(color: palette.base.color, location: 0), .init(color: palette.base.color.opacity(0.55), location: 0.45),
                                   .init(color: .clear, location: 0.9)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [palette.glow.color.opacity(0.85), .clear], center: UnitPoint(x: 0.15, y: 1.05), startRadius: 10, endRadius: 520)
            if showsCover {
                MusicCoverImage(thumbs: track.thumbnails, corner: 0, pixelHint: 96).artwork(of: .derive(track), slot: .backdrop)
                    .blur(radius: 80).scaleEffect(1.5).opacity(palette.isMonochrome ? 0.25 : 0.35).clipped()
                    .musicHideWhenReducedTransparency()
                    .id(track.uid)
                    .transition(.opacity)
            }
            LinearGradient(colors: [Color.black.opacity(increasedContrast ? 0.35 : 0.1), Color.black.opacity(increasedContrast ? 0.75 : 0.5)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - artwork

/// The cover: large and crisp, a little smaller while paused, sliding sideways to change song (left for next, right for previous).
struct LaydioNowPlayingArtwork: View {
    let hub: MusicHub
    let track: MusicTrack
    let palette: MusicArtworkPalette
    @State private var drag: CGFloat = 0
    @State private var skips = 0
    @State private var armed = false
    @State private var sideways = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let playing = hub.player.isPlaying
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            MusicCoverImage(thumbs: track.thumbnails, size: side, corner: 12, pixelHint: 1024).artwork(of: .derive(track))
                .shadow(color: Color.black.opacity(0.45), radius: playing ? 28 : 14, y: playing ? 18 : 8)
                .scaleEffect(playing || reduceMotion ? 1 : 0.86)
                .offset(x: drag)
                .rotation3DEffect(.degrees(reduceMotion ? 0 : Double(drag / 40)), axis: (x: 0, y: 1, z: 0))
                .frame(width: g.size.width, height: g.size.height)
                .id(track.uid)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity), removal: .opacity))
                .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8), value: playing)
                .gesture(DragGesture(minimumDistance: LaydioSwipe.slop)
                    .onChanged { v in
                        if !sideways, LaydioSwipe.axis(dx: v.translation.width, dy: v.translation.height) == .horizontal { sideways = true }
                        guard sideways else { return }
                        drag = LaydioSwipe.follow(v.translation.width, limit: g.size.width * 0.5)
                        let on = !hub.room.controlsLocked && LaydioSwipe.armed(translation: v.translation.width, width: g.size.width)
                        if on != armed { armed = on }
                    }
                    .onEnded { v in
                        let wasSideways = sideways
                        sideways = false; armed = false
                        if wasSideways, !hub.room.controlsLocked,
                           LaydioSwipe.commits(translation: v.translation.width, predicted: v.predictedEndTranslation.width, width: g.size.width) {
                            if v.translation.width < 0 { hub.player.next() } else { hub.player.previous() }
                            skips += 1
                        }
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { drag = 0 }
                    })
                .sensoryFeedback(.selection, trigger: armed) { _, on in on }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: skips)
        .accessibilityElement()
        .accessibilityLabel(Localized.string("Artwork for %@", track.title))
        .accessibilityAction(named: Localized.string("Next")) { if !hub.room.controlsLocked { hub.player.next() } }
        .accessibilityAction(named: Localized.string("Previous")) { if !hub.room.controlsLocked { hub.player.previous() } }
    }
}

// MARK: - progress

/// The position line and the times. Its own view: the 4 Hz position updates redraw only this, never the artwork or the lyrics.
/// A thin line without a knob; under the finger it thickens and the times brighten. A tick of haptics when the drag starts and when it lands.
struct LaydioNowPlayingProgress: View {
    let player: MusicPlayer
    let accent: Color
    let locked: Bool
    @State private var scrub: Double?
    @State private var landed = 0

    var body: some View {
        let dur = max(player.duration, 1)
        let known = player.duration > 0
        // `position` is the observed value the player ticks four times a second: reading it is what redraws this view. `livePosition` alone is
        // computed from the audio clock, which SwiftUI cannot observe, so the times stood still until something else changed.
        let _ = player.position
        let pos = scrub.map { $0 * dur } ?? min(player.livePosition, dur)
        let active = scrub != nil
        VStack(spacing: 6) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    LaydioCapsule().fill(Color.white.opacity(0.18))
                    LaydioCapsule().fill(active ? accent : Color.white.opacity(0.85)).frame(width: max(0, g.size.width * CGFloat(pos / dur)))
                }
                .frame(height: active ? 10 : 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard known, !locked else { return }
                        scrub = min(1, max(0, Double(v.location.x / max(1, g.size.width))))
                    }
                    .onEnded { _ in
                        if let s = scrub { player.seek(to: s * dur); landed += 1 }
                        scrub = nil
                    })
            }
            .frame(height: 28)
            .animation(.easeOut(duration: 0.15), value: active)
            .sensoryFeedback(.selection, trigger: active)
            .sensoryFeedback(.impact(weight: .light), trigger: landed)
            .accessibilityElement()
            .accessibilityLabel(Localized.string("Position"))
            .accessibilityValue(Localized.string("%1$@ of %2$@", MusicTime.clock(pos), MusicTime.clock(dur)))
            .accessibilityAdjustableAction { d in
                guard known, !locked else { return }
                player.seek(to: min(dur, max(0, pos + (d == .increment ? 15 : -15))))
            }
            HStack {
                Text(verbatim: MusicTime.clock(pos)).monospacedDigit()
                Spacer()
                if player.isBuffering {
                    Text(Localized.string("Loading")).accessibilityLabel(Localized.string("Loading"))
                }
                Spacer()
                Text(verbatim: known ? "-" + MusicTime.clock(max(0, dur - pos)) : "--:--").monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.white.opacity(active ? 0.95 : 0.55))
            .accessibilityHidden(true)
        }
    }
}

// MARK: - transport

/// Shuffle, previous, play or pause, next, repeat. Shuffle and repeat show their state by shape as well as colour (a filled plate and a dot).
/// Long-press shuffle for the shuffle styles and the Autoplay switch.
struct LaydioNowPlayingTransport: View {
    let hub: MusicHub
    let accent: Color
    var compact = false
    @State private var toggled = 0

    private var player: MusicPlayer { hub.player }

    var body: some View {
        let locked = hub.room.controlsLocked
        HStack(spacing: 0) {
            stateButton(symbol: "shuffle", on: player.shuffle, label: Localized.string("Shuffle"),
                        value: player.shuffle ? player.shuffleMode.shortTitle : Localized.string("Off")) {
                player.shuffle.toggle()
            }
            .contextMenu { MusicShuffleMenuContent(hub: hub) }
            Spacer(minLength: 4)
            skipButton("backward.fill", Localized.string("Previous")) { player.previous() }
            Spacer(minLength: 4)
            playButton
            Spacer(minLength: 4)
            skipButton("forward.fill", Localized.string("Next")) { player.next() }
            Spacer(minLength: 4)
            stateButton(symbol: player.repeatMode == .one ? "repeat.1" : "repeat", on: player.repeatMode != .off, label: Localized.string("Repeat"),
                        value: repeatValue) {
                player.repeatMode = switch player.repeatMode { case .off: .all; case .all: .one; case .one: .off }
            }
        }
        .disabled(locked)
        .sensoryFeedback(.selection, trigger: toggled)
    }

    private var repeatValue: String {
        switch player.repeatMode {
        case .off: Localized.string("Off")
        case .all: Localized.string("Repeat all")
        case .one: Localized.string("Repeat one")
        }
    }

    private var playButton: some View {
        let playing = player.isPlaying
        let size: CGFloat = compact ? 64 : 76
        return Button { player.toggle() } label: {
            ZStack {
                if player.isBuffering && playing {
                    ProgressView().controlSize(.large).tint(.white)
                } else {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: compact ? 40 : 48, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: size, height: size).contentShape(Rectangle())
        }
        .buttonStyle(LaydioPressStyle())
        .foregroundStyle(Color.white)
        .sensoryFeedback(.impact(weight: .medium), trigger: playing)
        .accessibilityLabel(playing ? MusicA11yLabels.pause : MusicA11yLabels.play)
        .accessibilityValue(player.isBuffering ? Localized.string("Loading") : "")
    }

    private func skipButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: compact ? 28 : 34, weight: .bold))
                .frame(width: 60, height: 60).contentShape(Rectangle())
        }
        .buttonStyle(LaydioPressStyle())
        .foregroundStyle(Color.white)
        .accessibilityLabel(label)
    }

    private func stateButton(symbol: String, on: Bool, label: String, value: String, action: @escaping () -> Void) -> some View {
        Button { action(); toggled += 1 } label: {
            Image(systemName: symbol).font(.laydio(19, weight: .bold))
                .frame(width: 44, height: 44)
                .background(on ? accent.opacity(0.22) : .clear, in: LaydioIconShape())
                .overlay(alignment: .bottom) { if on { Circle().fill(accent).frame(width: 4, height: 4).offset(y: 5) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(on ? accent : Color.white.opacity(0.7))
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// A press that answers at once: a quick scale down under the finger, released with a spring.
struct LaydioPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .hoverEffect(.highlight)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - volume

/// The app's own volume, under the transport on tall screens.
struct LaydioNowPlayingVolume: View {
    let player: MusicPlayer
    @State private var dragging: Double?

    var body: some View {
        let v = dragging ?? Double(player.volume)
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.caption)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    LaydioCapsule().fill(Color.white.opacity(0.18))
                    LaydioCapsule().fill(Color.white.opacity(0.75)).frame(width: g.size.width * CGFloat(v))
                }
                .frame(height: dragging != nil ? 10 : 5).frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { d in let f = min(1, max(0, Double(d.location.x / max(1, g.size.width)))); dragging = f; player.volume = Float(f) }
                    .onEnded { _ in dragging = nil })
            }
            .frame(height: 28)
            .animation(.easeOut(duration: 0.15), value: dragging != nil)
            .accessibilityElement().accessibilityLabel(MusicA11yLabels.volume).accessibilityValue("\(Int(v * 100))%")
            .accessibilityAdjustableAction { d in player.volume = Float(min(1, max(0, v + (d == .increment ? 0.1 : -0.1)))) }
            Image(systemName: "speaker.wave.3.fill").font(.caption)
        }
        .foregroundStyle(Color.white.opacity(0.55))
    }
}

/// The system AirPlay / audio-route button.
struct LaydioRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor.white.withAlphaComponent(0.75)
        v.activeTintColor = UIColor.white
        v.prioritizesVideoDevices = false
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif
