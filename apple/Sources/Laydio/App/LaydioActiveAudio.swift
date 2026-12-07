import SwiftUI

/// Which of the three players the mini player and Now Playing show: the one that owns the audio; with no owner (all paused or closed), the one that still
/// holds something, podcast before live before music. One answer for every surface, so the mini player never shows a song while a podcast plays.
enum LaydioActiveAudio: Equatable, Sendable {
    case music, podcast, live

    static func resolve(owner: MediaSource?, music: Bool, podcast: Bool, live: Bool) -> LaydioActiveAudio? {
        switch owner {
        case .podcasts? where podcast: return .podcast
        case .liveRadio? where live: return .live
        case .music? where music: return .music
        default: break
        }
        if podcast { return .podcast }
        if live { return .live }
        if music { return .music }
        return nil
    }

    @MainActor static func current(music hub: MusicHub, podcasts: PodcastsHub = .shared, radio: LiveRadioHub = .shared, ownership: AudioOwnership = .shared) -> LaydioActiveAudio? {
        resolve(owner: ownership.owner, music: hub.player.current != nil, podcast: podcasts.player.current != nil, live: radio.player.station != nil)
    }
}

#if os(iOS)

/// The mini player for whatever is active: the song bar, the podcast bar or the live bar. Same height, same place, same gestures where they mean something.
struct LaydioActiveMiniPlayer: View {
    let hub: MusicHub
    let zoom: Namespace.ID
    var podcasts: PodcastsHub = .shared
    var radio: LiveRadioHub = .shared

    var body: some View {
        switch LaydioActiveAudio.current(music: hub, podcasts: podcasts, radio: radio) {
        case .podcast?: LaydioPodcastMiniPlayer(podcasts: podcasts, zoom: zoom)
        case .live?: LaydioLiveMiniPlayer(radio: radio, zoom: zoom)
        case .music?: LaydioMiniPlayer(hub: hub, zoom: zoom)
        case nil: EmptyView()
        }
    }
}

/// A podcast in the mini player: the episode and its show, play or pause, skip forward by the show's interval, and the place as a hairline. Tap opens the
/// podcast Now Playing; a long press offers the show, Up Next and closing the episode.
struct LaydioPodcastMiniPlayer: View {
    static let artworkID = "laydio.podcast.artwork"
    let podcasts: PodcastsHub
    let zoom: Namespace.ID
    @State private var taps = 0

    var body: some View {
        let p = podcasts.player
        if let c = p.current {
            HStack(spacing: 12) {
                ArtworkImage(url: c.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                    .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .matchedTransitionSource(id: Self.artworkID, in: zoom)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: c.title).font(.subheadline.weight(.bold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(1)
                    Text(verbatim: p.failed ? Localized.string("Couldn't play this episode") : c.showTitle).font(.footnote)
                        .foregroundStyle(p.failed ? ColorTokens.warning : ColorTokens.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { p.toggle(); taps += 1 } label: {
                    Image(systemName: p.failed ? "arrow.clockwise" : (p.isPlaying ? "pause.fill" : "play.fill")).font(.title3.weight(.bold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(LaydioPressStyle())
                .accessibilityLabel(p.failed ? Localized.string("Try Again") : (p.isPlaying ? MusicA11yLabels.pause : MusicA11yLabels.play))
                Button { p.skipForward(); taps += 1 } label: {
                    Image(systemName: LaydioPodcastSkip.symbol(forward: true, seconds: p.library.skipForward(for: c.feedURL))).font(.body.weight(.bold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(LaydioPressStyle())
                .accessibilityLabel(Localized.string("Skip forward %@ seconds", "\(p.library.skipForward(for: c.feedURL))"))
            }
            .foregroundStyle(ColorTokens.textPrimary)
            .padding(.leading, 12).padding(.trailing, 4)
            .frame(minHeight: 48)
            .overlay(alignment: .bottom) { LaydioPodcastMiniProgress(player: p).padding(.horizontal, 14) }
            .contentShape(Rectangle())
            .onTapGesture { p.panelOpen = true }
            .contextMenu {
                Button(Localized.string("Go to Show"), systemImage: "mic") {
                    podcasts.nav.select(.discover)
                    podcasts.open(PodcastSubscription(feedURL: c.feedURL, title: c.showTitle, author: "", artwork: c.artwork))
                    MusicHub.shared.nav.select(.podcasts)
                }
                Button(Localized.string("Close Episode"), systemImage: "xmark") { p.close() }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: Localized.string("Open Now Playing")) { p.panelOpen = true }
        }
    }
}

/// The skip symbols the system has for the common intervals; anything else uses the plain arrows.
enum LaydioPodcastSkip {
    static func symbol(forward: Bool, seconds: Int) -> String {
        let known = [5, 10, 15, 30, 45, 60, 75, 90]
        let dir = forward ? "goforward" : "gobackward"
        return known.contains(seconds) ? "\(dir).\(seconds)" : dir
    }
}

private struct LaydioPodcastMiniProgress: View {
    let player: PodcastPlayer
    var body: some View {
        let d = player.duration
        GeometryReader { g in
            LaydioCapsule().fill(ColorTokens.textPrimary.opacity(0.85))
                .frame(width: d > 0 ? g.size.width * CGFloat(min(1, max(0, player.position / d))) : 0, height: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LaydioCapsule().fill(ColorTokens.textPrimary.opacity(0.12)).frame(height: 2))
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

/// A live station in the mini player: the station, what is on air (or the connection state), play or stop. No progress line: a live stream has none.
struct LaydioLiveMiniPlayer: View {
    static let artworkID = "laydio.live.artwork"
    let radio: LiveRadioHub
    let zoom: Namespace.ID
    @State private var taps = 0

    var body: some View {
        let p = radio.player
        if let s = p.station {
            HStack(spacing: 12) {
                LaydioStationLogo(station: s, size: 40)
                    .matchedTransitionSource(id: Self.artworkID, in: zoom)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        LaydioLiveBadge(state: p.state, small: true)
                        Text(verbatim: s.name).font(.subheadline.weight(.bold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(1)
                    }
                    Text(verbatim: LaydioLiveWords.subtitle(p)).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { p.toggle(); taps += 1 } label: {
                    ZStack {
                        if p.state == .connecting { ProgressView() }
                        else { Image(systemName: p.isPlaying ? "stop.fill" : "play.fill").font(.title3.weight(.bold)).contentTransition(.symbolEffect(.replace)) }
                    }
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(LaydioPressStyle())
                .accessibilityLabel(p.isPlaying ? Localized.string("Stop") : MusicA11yLabels.play)
            }
            .foregroundStyle(ColorTokens.textPrimary)
            .padding(.leading, 12).padding(.trailing, 4)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .onTapGesture { radio.expanded = true }
            .contextMenu {
                Button(radio.library.isFavourite(s.id) ? Localized.string("Remove from Favorites") : Localized.string("Add to Favorites"),
                       systemImage: radio.library.isFavourite(s.id) ? "star.slash" : "star") { radio.library.toggleFavourite(s) }
                Button(Localized.string("Close Station"), systemImage: "xmark") { p.close() }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: Localized.string("Open Now Playing")) { radio.expanded = true }
        }
    }
}

#endif
