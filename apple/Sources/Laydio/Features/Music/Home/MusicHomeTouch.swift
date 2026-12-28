#if os(iOS)
import SwiftUI

// Listen Now on iPhone and iPad. The feed, its rows and their order are the shared ones (`MusicHomeFeedModel`, `MusicHomeRowPlan`); every tap goes
// through the same actions as on the Mac (`MusicHomeActions`, the header's quick actions, the hero's primary). Only the composition is touch-made:
// a phone column under 700 pt (also a narrow iPad window), a wider editorial layout from there.

/// Sizes of the touch composition, by layout class: compact is the phone (or a narrow iPad window), anything wider is the iPad.
struct MusicHomeTouchMetrics {
    let cls: MusicLayoutClass
    var isPad: Bool { cls >= .medium }
    var margin: CGFloat { MusicLayoutGrid.pageMargin(for: cls) }
    var sectionGap: CGFloat { isPad ? 32 : 28 }
    var headingGap: CGFloat { isPad ? 14 : 12 }
    var shelfSpacing: CGFloat { isPad ? 16 : 12 }
    var heroPadHeight: CGFloat { cls >= .expanded ? 360 : 320 }

    func continueColumns(accessibility: Bool) -> Int {
        if accessibility { return isPad ? 2 : 1 }
        switch cls {
        case .compact: return 2
        case .medium: return 2
        case .expanded, .wide: return 3
        }
    }

    func width(_ style: MusicHomeTouchShelfStyle) -> CGFloat {
        switch style {
        case .feature: isPad ? 212 : 168
        case .standard: isPad ? 172 : 140
        case .round: isPad ? 140 : 112
        case .trackRows: 0
        }
    }

    /// Track columns of a paged song list: one with a peek of the next on a phone, two and a peek on an iPad, three on a wide one.
    var trackColumnSpan: (count: Int, span: Int) {
        switch cls {
        case .compact: (10, 9)
        case .medium: (9, 4)
        case .expanded, .wide: (13, 4)
        }
    }
}

/// How a shelf is drawn, by what it holds: people round, the big personal mixes larger, plays you repeat as song rows, the rest square.
enum MusicHomeTouchShelfStyle: Equatable {
    case feature, standard, round, trackRows

    static func style(for section: HomeSection) -> MusicHomeTouchShelfStyle {
        let items = section.items
        if !items.isEmpty, items.allSatisfy({ $0.kind == .artist }) { return .round }
        switch section.kind {
        case .onRepeat, .recentlyPlayed:
            return !items.isEmpty && items.allSatisfy({ $0.kind == .track && $0.track != nil }) ? .trackRows : .standard
        case .madeForYou, .newForYou, .because, .timeOfDay, .genrePicks: return .feature
        default: return .standard
        }
    }
}

// MARK: shared pieces

/// A section heading of the touch page: the title, the line that says why the section is there, and an optional trailing action.
struct MusicHomeTouchHeading<Trailing: View>: View {
    let title: String
    var reason: String?
    @ViewBuilder var trailing: Trailing
    @Environment(\.musicLayoutClass) private var cls
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var padSize: CGFloat = 26

    var body: some View {
        // at the accessibility text sizes the title takes the line and its action goes under it
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: MusicSpace.sm))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title)
                    .font(cls >= .medium ? .system(size: padSize, weight: .bold) : .system(.title2, weight: .bold))
                    .foregroundStyle(ColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                // The reason line ("Fans of … also play these") is not drawn on touch: a heading is one line. VoiceOver still hears it.
            }
            .accessibilityHint(reason ?? "")
            if !typeSize.isAccessibilitySize { Spacer(minLength: MusicSpace.sm) }
            trailing
        }
    }
}

extension MusicHomeTouchHeading where Trailing == EmptyView {
    init(title: String, reason: String? = nil) { self.title = title; self.reason = reason; self.trailing = EmptyView() }
}

/// A row that scrolls sideways from edge to edge: it starts at the page margin and runs out under the screen edge, and stops on a card.
struct MusicHomeTouchRail<Content: View>: View {
    var spacing: CGFloat
    var alignment: VerticalAlignment = .top
    @ViewBuilder var content: Content
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let margin = MusicLayoutGrid.pageMargin(for: cls)
        ScrollView(.horizontal) {
            LazyHStack(alignment: alignment, spacing: spacing) { content }
                .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .padding(.horizontal, -margin)
    }
}

/// One song as a compact touch row: cover, title, artists, and the song menu. The row plays its list from this song.
struct MusicHomeTouchTrackRow: View {
    let track: MusicTrack
    let hub: MusicHub
    var number: Int?
    var showsLike = false
    let play: () -> Void
    @Environment(\.laydioAccent) private var accent
    @ScaledMetric(relativeTo: .body) private var art: CGFloat = 48

    private var isCurrent: Bool { hub.player.current?.uid == track.uid }
    private var liked: Bool { hub.library.isLiked(track) }

    var body: some View {
        HStack(spacing: MusicSpace.sm) {
            Button(action: play) {
                HStack(spacing: MusicSpace.sm) {
                    if let number {
                        Text(verbatim: number.formatted())
                            .font(.system(.subheadline, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(isCurrent ? accent : ColorTokens.textSecondary)
                            .frame(minWidth: 22, alignment: .trailing)
                    }
                    MusicArtwork(track: track, size: min(art, 64), corner: MusicCorner.control)
                        .overlay {
                            if isCurrent {
                                RoundedRectangle(cornerRadius: MusicCorner.control, style: .continuous).fill(MusicTokens.scrim)
                                Image(systemName: hub.player.isPlaying ? "waveform" : "play.fill").font(.footnote.weight(.semibold)).foregroundStyle(MusicInk.onArtwork)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: track.shownTitle)
                            .font(.system(.body, weight: .medium))
                            .foregroundStyle(isCurrent ? accent : ColorTokens.textPrimary).lineLimit(1)
                        Text(verbatim: track.displayArtistLine)
                            .font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: MusicTokens.hitTarget + 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(track.shownTitle), \(track.artistLine)").accessibilityHint(Localized.string("Plays this song"))
            .atlas("control.music.homeTopTrackRow")
            if showsLike {
                Button { MusicEntityActions.toggleLike(track, hub: hub) } label: {
                    Image(systemName: liked ? "heart.fill" : "heart").font(.body).foregroundStyle(liked ? accent : ColorTokens.textSecondary)
                        .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(liked ? Localized.string("Unlike") : Localized.string("Like")).atlas("control.music.homeTopTrackLike")
                .sensoryFeedback(.selection, trigger: liked)
            }
            Menu { MusicTrackMenuContent(track: track, hub: hub) } label: {
                Image(systemName: "ellipsis").font(.body).foregroundStyle(ColorTokens.textSecondary)
                    .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .accessibilityLabel(Localized.string("More actions for %@", track.shownTitle)).atlas("control.music.homeTopTrackMore")
        }
        .contextMenu { MusicTrackMenuContent(track: track, hub: hub) }
    }
}

/// Songs in columns of `rows` that page sideways (a phone shows one column and the edge of the next).
struct MusicHomeTouchTrackPages: View {
    let tracks: [MusicTrack]
    let hub: MusicHub
    var rows = 4
    let play: (Int) -> Void
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        let columns = stride(from: 0, to: tracks.count, by: rows).map { Array(tracks.indices[$0..<min($0 + rows, tracks.count)]) }
        MusicHomeTouchRail(spacing: metrics.shelfSpacing) {
            ForEach(columns, id: \.first) { column in
                VStack(spacing: 0) {
                    ForEach(column, id: \.self) { i in
                        MusicHomeTouchTrackRow(track: tracks[i], hub: hub) { play(i) }
                        if i != column.last { Divider().overlay(ColorTokens.line).padding(.leading, 60) }
                    }
                    Spacer(minLength: 0)
                }
                .containerRelativeFrame(.horizontal, count: metrics.trackColumnSpan.count, span: metrics.trackColumnSpan.span, spacing: metrics.shelfSpacing)
            }
        }
    }
}

// MARK: header

/// A quick action as an icon in the accent and a word, side by side, with no plate behind it.
private struct HomeQuickActionLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: MusicSpace.xs) {
            configuration.icon.foregroundStyle(ColorTokens.textPrimary.opacity(0.92))
            configuration.title
        }
    }
}

/// The top of the touch page: the greeting over the large page title with Refresh beside it, then the quick actions as capsules that scroll sideways.
struct MusicHomeTouchHeader: View {
    let hub: MusicHub
    let refreshing: Bool
    let onRefresh: () -> Void
    @Environment(\.musicLayoutClass) private var cls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var padTitle: CGFloat = 40

    var body: some View {
        let shared = MusicHomeHeader(hub: hub, refreshing: refreshing, onRefresh: onRefresh)
        let recent = MusicHomeHeader.recentTracks(hub: hub, now: Date())
        let liked = hub.library.liked.filter { !hub.library.isBlacklisted($0) }
        let current = hub.player.current
        let canRadio = current.map { hub.registry.provider(id: $0.providerID) is any MusicMetadataProvider } ?? false
        let actions = MusicHomeQuickAction.available(hasRecent: !recent.isEmpty, hasLiked: !liked.isEmpty, canRadio: canRadio, paused: hub.gated) + (hub.gated ? [] : [.identifySong])
        VStack(alignment: .leading, spacing: MusicSpace.md) {
            HStack(alignment: .bottom, spacing: MusicSpace.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Localized.string(MusicHomeGreeting.text(hour: Calendar.current.component(.hour, from: Date()))))
                        .font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textSecondary)
                    Text(verbatim: Localized.string("Listen Now"))
                        .font(cls >= .medium ? .system(size: padTitle, weight: .heavy).width(.condensed) : Typography.pageTitle)
                        .foregroundStyle(ColorTokens.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                // no Refresh button on touch: Listen Now refreshes itself every 30 minutes in the background (`MusicScreenAutoRefresh`)
                MusicNoticeBell(hub: hub)
                LaydioSearchButton(hub: hub, inPage: true)
                LaydioPlacesMenu(hub: hub, inPage: true)
            }
            MusicHomeTouchRail(spacing: MusicSpace.md, alignment: .center) {
                ForEach(actions, id: \.self) { action in
                    Button { shared.run(action, recent: recent, liked: liked, current: current) } label: {
                        Label(shared.title(action), systemImage: shared.symbol(action))
                            .font(.system(.subheadline, weight: .semibold))
                            .labelStyle(HomeQuickActionLabel())
                            .padding(.horizontal, MusicSpace.md)
                            .frame(minHeight: MusicTokens.hitTarget)
                            .background(Color.white.opacity(0.09), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ColorTokens.textPrimary)
                    .accessibilityLabel(shared.title(action))
                    .atlasCovers("control.music.homePlayRecent").atlas(shared.atlasID(action))
                }
            }
        }
    }
}

// MARK: continue listening

/// Continue listening as a touch grid: two compact tiles side by side on a phone (one at the accessibility text sizes), more on an iPad.
struct MusicHomeTouchContinue: View {
    let items: [HomeItem]
    let hub: MusicHub
    @Environment(\.musicLayoutClass) private var cls
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        let tracks = items.compactMap(\.track)
        let columns = metrics.continueColumns(accessibility: typeSize.isAccessibilitySize)
        VStack(alignment: .leading, spacing: metrics.headingGap) {
            MusicHomeTouchHeading(title: Localized.string("Continue listening"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), alignment: .leading, spacing: 10) {
                ForEach(items.prefix(MusicHomeLayout.continueLimit), id: \.id) { item in
                    if let t = item.track { MusicHomeTouchContinueTile(track: t, queue: tracks, hub: hub) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct MusicHomeTouchContinueTile: View {
    let track: MusicTrack
    let queue: [MusicTrack]
    let hub: MusicHub
    @Environment(\.laydioAccent) private var accent
    @ScaledMetric(relativeTo: .subheadline) private var art: CGFloat = 56

    private var isCurrent: Bool { hub.player.current?.uid == track.uid }
    private var playing: Bool { isCurrent && hub.player.isPlaying }

    var body: some View {
        let side = min(art, 72)
        let shape = RoundedRectangle(cornerRadius: MusicCorner.card, style: .continuous)
        Button(action: activate) {
            HStack(spacing: MusicSpace.sm) {
                MusicArtwork(track: track, size: side, corner: MusicCorner.control)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: MusicCorner.control, style: .continuous).fill(MusicTokens.scrim)
                            Image(systemName: playing ? "pause.fill" : "play.fill").font(.body.weight(.semibold)).foregroundStyle(MusicInk.onArtwork)
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: track.shownTitle)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(isCurrent ? accent : ColorTokens.textPrimary).lineLimit(2)
                    Text(verbatim: track.displayArtistLine).font(.caption).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                    if isCurrent, MusicHomeContinueRules.showsProgress(isPodcast: track.isPodcast, durationSeconds: Double(track.durationMs) / 1000) {
                        MusicHomeContinueProgress(hub: hub).padding(.top, 2)
                    }
                }
                .padding(.vertical, 6)
                Spacer(minLength: MusicSpace.xs)
            }
            .frame(maxWidth: .infinity, minHeight: side, alignment: .leading)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .contextMenu { MusicTrackMenuContent(track: track, hub: hub) }
        .accessibilityLabel(label)
        .accessibilityHint(isCurrent ? Localized.string("Resumes or pauses playback") : Localized.string("Plays this song"))
        .atlas("control.music.homeContinueCard")
    }

    private var label: String {
        let base = "\(track.shownTitle), \(track.artistLine)"
        guard isCurrent else { return base }
        return playing ? Localized.string("%@, playing now", base) : Localized.string("%@, paused", base)
    }

    private func activate() {
        MusicDebugLog.log("home", "continue tile tapped: \(track.title) current=\(isCurrent)")
        if isCurrent { hub.player.toggle(); return }
        if let i = queue.firstIndex(where: { $0.uid == track.uid }) { hub.play(queue, at: i) } else { hub.play([track], at: 0) }
    }
}

// MARK: hero

/// The one big card, touch-made: on a phone the artwork fills a 4:3 card and the words sit on its lower edge; on an iPad the cover stands at the
/// left and the words take the wider right side over the cover's own colours. The pick, its reason and both buttons are the shared card's.
struct MusicHomeTouchHero: View {
    let hero: HomeHero
    let hub: MusicHub
    @Environment(\.musicLayoutClass) private var cls
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var padTitle: CGFloat = 38
    @State private var width: CGFloat = 0

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        Group {
            if metrics.isPad { pad(metrics) } else { phone }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Localized.string("%1$@: %2$@", hero.reason, hero.item.title))
    }

    private var shared: MusicHomeHeroCard { MusicHomeHeroCard(hero: hero, hub: hub) }
    private var item: HomeItem { hero.item }
    private var thumbs: [MusicThumbnail] { item.kind == .artist ? MusicArtistPortrait.portraits(item.thumbnails) : item.thumbnails }

    /// The phone hero: the whole cover (never cropped), over the cover's own colours washed across the card, the words under it. About 4:3 at the standard text size; it grows with the
    /// text instead of clipping it.
    private var phone: some View {
        let shape = RoundedRectangle(cornerRadius: MusicCorner.immersive, style: .continuous)
        let round = item.kind == .artist
        let side = min(max(width * 0.40, 112), 168)
        let cover = MusicCoverImage(thumbs: thumbs, artworkClass: .hero, size: side, corner: round ? side / 2 : MusicCorner.cardLarge, seed: item.title, subject: MusicHomeActions.artworkSubject(of: item))
            .musicElevation(.floating, cornerRadius: round ? side / 2 : MusicCorner.cardLarge)
            .accessibilityHidden(true)
        let text = words(titleFont: .system(.title2, weight: .bold), ink: MusicInk.onArtwork, secondary: MusicInk.onArtworkSecondary, lines: 3)
        return Group {
            // cover at the left and the words beside it, centred on it; only the largest accessibility sizes stack them
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: MusicSpace.md) { cover; text }
            } else {
                HStack(alignment: .center, spacing: MusicSpace.md) { cover; text.frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .padding(MusicSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                ColorTokens.elevated
                MusicHeroBackdrop(thumbs: item.thumbnails)
                LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.35), .init(color: .black.opacity(0.45), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
        }
        .clipShape(shape)
        .contentShape(shape)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func pad(_ metrics: MusicHomeTouchMetrics) -> some View {
        let shape = RoundedRectangle(cornerRadius: MusicCorner.immersiveLarge, style: .continuous)
        let art = metrics.heroPadHeight - MusicSpace.xl * 2
        return HStack(alignment: .center, spacing: MusicSpace.xxl) {
            if !typeSize.isAccessibilitySize {
                MusicCoverImage(thumbs: thumbs, artworkClass: .hero, size: art, corner: item.kind == .artist ? art / 2 : MusicCorner.cardLarge,
                                seed: item.title, subject: MusicHomeActions.artworkSubject(of: item))
                    .musicElevation(.floating, cornerRadius: item.kind == .artist ? art / 2 : MusicCorner.cardLarge)
                    .accessibilityHidden(true)
            }
            words(titleFont: .system(size: padTitle, weight: .bold), ink: MusicInk.onArtwork, secondary: MusicInk.onArtworkSecondary, lines: 3)
                .frame(maxWidth: 520, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(MusicSpace.xl)
        .frame(maxWidth: .infinity, minHeight: metrics.heroPadHeight, alignment: .leading)
        .background { MusicHeroBackdrop(thumbs: item.thumbnails).accessibilityHidden(true) }
        .clipShape(shape)
        .contentShape(shape)
    }

    private func words(titleFont: Font, ink: Color, secondary: Color, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: MusicSpace.xs) {
            Text(verbatim: hero.reason)
                .font(.system(.caption, weight: .semibold)).foregroundStyle(secondary).lineLimit(2)
            Button { MusicDebugLog.log("home", "hero title tapped: \(item.title)"); MusicHomeActions.open(item, hub: hub) } label: {
                Text(verbatim: item.title).font(titleFont).foregroundStyle(ink).lineLimit(lines).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityLabel(Localized.string("Open %@", item.title)).atlas("control.music.homeHeroTitle")
            if !item.subtitle.isEmpty {
                Text(verbatim: item.subtitle).font(.subheadline).foregroundStyle(ink.opacity(0.85)).lineLimit(1)
            }
            ViewThatFits(in: .horizontal) {
              HStack(spacing: MusicSpace.sm) { heroButtons(ink: ink) }
              VStack(alignment: .leading, spacing: MusicSpace.sm) { heroButtons(ink: ink) }
            }
            .padding(.top, MusicSpace.xs)
        }
    }

    @ViewBuilder private func heroButtons(ink: Color) -> some View {
                Button { shared.primary() } label: {
                    Label(shared.primaryTitle, systemImage: shared.primarySymbol)
                        .font(.system(.subheadline, weight: .heavy))
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, MusicSpace.lg).frame(minHeight: MusicTokens.hitTarget)
                        .background(ColorTokens.accent, in: LaydioCapsule())
                        .foregroundStyle(ColorTokens.onAccent(ColorTokens.accent))
                        .contentShape(LaydioCapsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Localized.string("%1$@ %2$@", shared.primaryTitle, item.title)).atlas("control.music.homeHeroPlay")
                if shared.showsOpen {
                    Button { MusicDebugLog.log("home", "hero open tapped"); MusicHomeActions.open(item, hub: hub) } label: {
                        Text(Localized.string("Open"))
                            .font(.system(.subheadline, weight: .semibold))
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, MusicSpace.lg).frame(minHeight: MusicTokens.hitTarget)
                            .background(.white.opacity(0.16), in: LaydioCapsule())
                            .foregroundStyle(ink)
                            .contentShape(LaydioCapsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Localized.string("Open %@", item.title)).atlas("control.music.homeHeroOpen")
                }
    }
}

// MARK: quick picks, shelves, top tracks

struct MusicHomeTouchQuickPicks: View {
    let section: HomeSection
    let hub: MusicHub
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let tracks = section.items.compactMap(\.track)
        VStack(alignment: .leading, spacing: MusicHomeTouchMetrics(cls: cls).headingGap) {
            MusicHomeTouchHeading(title: section.title, reason: section.reason)
            MusicHomeTouchTrackPages(tracks: tracks, hub: hub) { i in
                if let item = section.items.first(where: { $0.track?.uid == tracks[i].uid }) { MusicHomeActions.noteUsed(item) }
                hub.play(tracks, at: i)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// One shelf of Listen Now on touch, drawn by what it holds (`MusicHomeTouchShelfStyle`). Past eight items "See All" opens every item in a grid.
struct MusicHomeTouchShelf: View {
    let section: HomeSection
    let hub: MusicHub
    @Environment(\.musicLayoutClass) private var cls
    @State private var showingAll = false

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        let style = MusicHomeTouchShelfStyle.style(for: section)
        let items = section.items
        let queue = items.compactMap(\.track)
        let shown = Array(items.prefix(16))
        VStack(alignment: .leading, spacing: metrics.headingGap) {
            MusicHomeTouchHeading(title: section.title, reason: section.reason) {
                if items.count > 8 {
                    Button(Localized.string("See All")) { showingAll = true }
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(ColorTokens.textSecondary)
                        .frame(minHeight: MusicTokens.hitTarget)
                        .accessibilityLabel(Localized.string("Show all in %@", section.title)).atlas("control.music.showAll")
                }
            }
            switch style {
            case .trackRows:
                let rowItems = Array(shown.filter { $0.track != nil })
                MusicHomeTouchTrackPages(tracks: rowItems.compactMap(\.track), hub: hub, rows: 3) { i in MusicHomeActions.tap(rowItems[i], queue: queue, hub: hub) }
            default:
                MusicHomeTouchRail(spacing: metrics.shelfSpacing) {
                    ForEach(shown, id: \.id) { MusicHomeTile(item: $0, hub: hub, width: metrics.width(style), queue: queue) }
                }
            }
        }
        .sheet(isPresented: $showingAll) {
            MusicShowAllSheet(title: section.title, hub: hub) {
                ForEach(items, id: \.id) { MusicHomeTile(item: $0, hub: hub, width: nil, queue: queue) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(section.title)
    }
}

/// "Your top tracks" as a numbered list: one column on a phone, two on an iPad. The order and the rows are the feed's.
struct MusicHomeTouchTopTracks: View {
    let tracks: [MusicTrack]
    let hub: MusicHub
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        VStack(alignment: .leading, spacing: metrics.headingGap) {
            MusicHomeTouchHeading(title: Localized.string("Your top tracks"))
            if metrics.isPad {
                let half = (tracks.count + 1) / 2
                HStack(alignment: .top, spacing: MusicSpace.xl) {
                    column(Array(tracks.indices.prefix(half)))
                    column(Array(tracks.indices.dropFirst(half)))
                }
            } else {
                column(Array(tracks.indices))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func column(_ indices: [Int]) -> some View {
        VStack(spacing: 0) {
            ForEach(indices, id: \.self) { i in
                MusicHomeTouchTrackRow(track: tracks[i], hub: hub, number: i + 1, showsLike: true) { play(i) }
                if i != indices.last { Divider().overlay(ColorTokens.line).padding(.leading, 92) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func play(_ i: Int) {
        MusicDebugLog.log("home", "top track tapped: \(tracks[i].title)")
        hub.play(tracks, at: i)
    }
}

// MARK: films and people

/// The connected block on touch: films as wide landscape cards, people as portraits, everything else square. The shelves, their order and what a
/// tile opens are the shared block's; it refreshes the pictures in place the same way.
struct MusicHomeTouchGraph: View {
    let hub: MusicHub
    let model: MusicHomeFeedModel
    @State private var rt = MusicFillRuntime.shared
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        let shelves = MusicConnectedHomeBlock.shown(MusicConnectedHomeBlock.withoutHidden(model.graph, hidden: MusicHiddenRecommendations.shared.set))
        VStack(alignment: .leading, spacing: metrics.sectionGap) {
            ForEach(shelves) { shelf in
                VStack(alignment: .leading, spacing: metrics.headingGap) {
                    MusicHomeTouchHeading(title: shelf.title, reason: shelf.reason)
                    MusicHomeTouchRail(spacing: metrics.shelfSpacing) {
                        ForEach(Array(shelf.tiles.prefix(16)), id: \.id) { tile in card(tile, metrics: metrics) }
                    }
                }
                .accessibilityElement(children: .contain)
            }
            if shelves.isEmpty, model.graphPhase == .loading || (model.graphPhase == .idle && !hub.gated) { MusicHomeTouchShelfSkeleton() }
        }
        .task(id: "\(rt.revision)|\(model.composing)") {
            guard rt.revision > 0, !model.composing, let seed = model.feed?.seed else { return }
            await model.loadGraph(hub: hub, seed: seed, force: false)
        }
    }

    @ViewBuilder private func card(_ tile: MusicFillTile, metrics: MusicHomeTouchMetrics) -> some View {
        switch tile.kind {
        case .film: MusicHomeTouchFilmCard(tile: tile, width: metrics.isPad ? 300 : 248) { MusicFillRuntime.shared.open(tile, hub: hub) }
        case .musicDirector, .singer, .lyricist, .actor, .person: MusicFillTileCard(tile: tile, hub: hub, width: metrics.isPad ? 132 : 108)
        default: MusicFillTileCard(tile: tile, hub: hub, width: metrics.width(.standard))
        }
    }
}

/// A film as a landscape card: the poster cropped to a wide frame (faces sit high, so the top stays), the title and its line under it.
struct MusicHomeTouchFilmCard: View {
    let tile: MusicFillTile
    let width: CGFloat
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MusicCorner.cardLarge, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: MusicSpace.xs) {
                Color.clear
                    .frame(width: width, height: width * 0.5625)
                    .overlay {
                        MusicCoverImage(thumbs: MusicGraphThumbs.thumbs(tile.imageRef), artworkClass: .tile, corner: 0, seed: tile.title,
                                        subject: .card(.film, name: tile.title, entity: tile.entity, year: tile.year), slot: .poster).anchored(.top)
                    }
                    .clipShape(shape)
                    .desktopOutline { shape.strokeBorder(ColorTokens.line, lineWidth: 0.75) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: tile.title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(1)
                    if !tile.subtitle.isEmpty { Text(verbatim: tile.subtitle).font(.caption).foregroundStyle(ColorTokens.textSecondary).lineLimit(1) }
                }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tile.subtitle.isEmpty ? tile.title : "\(tile.title), \(tile.subtitle)")
        .accessibilityAddTraits(.isButton)
        .atlas("control.music.homeTile")
    }
}

// MARK: welcome, explore more, note, skeleton

/// The new listener's welcome, touch-made: one editorial card, the same three first steps (stacked on a phone, side by side on an iPad).
struct MusicHomeTouchWelcome: View {
    let hub: MusicHub
    let onImport: () -> Void
    @Environment(\.musicLayoutClass) private var cls
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        let isPad = MusicHomeTouchMetrics(cls: cls).isPad
        VStack(alignment: .leading, spacing: MusicSpace.md) {
            Image(systemName: "sparkles").font(.title2).foregroundStyle(accent).accessibilityHidden(true)
            Text(verbatim: Localized.string("Start with music you will like"))
                .font(.system(isPad ? .largeTitle : .title, weight: .heavy).width(.condensed))
                .foregroundStyle(ColorTokens.textPrimary).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: Localized.string("Play a few songs and this page turns into yours: mixes, new releases from artists you play, and a front page that changes every visit."))
                .font(.body).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
            let layout = isPad ? AnyLayout(HStackLayout(spacing: MusicSpace.sm)) : AnyLayout(VStackLayout(spacing: MusicSpace.xs))
            layout {
                step(Localized.string("Explore charts"), "chart.bar", primary: true, atlas: "control.music.homeWelcomeExplore") {
                    MusicDebugLog.log("home", "welcome: explore charts"); hub.nav.select(.explore)
                }
                step(Localized.string("Open Radio"), "dot.radiowaves.left.and.right", atlas: "control.music.homeWelcomeRadio") {
                    MusicDebugLog.log("home", "welcome: open radio"); hub.nav.select(.radio)
                }
                step(Localized.string("Import or open a link"), "link", atlas: "control.music.homeWelcomeImport") {
                    MusicDebugLog.log("home", "welcome: import or open a link"); onImport()
                }
            }
            .padding(.top, MusicSpace.xs)
        }
        .padding(isPad ? MusicSpace.xxl : MusicSpace.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ColorTokens.card, in: RoundedRectangle(cornerRadius: MusicCorner.immersive, style: .continuous))
        .desktopOutline { RoundedRectangle(cornerRadius: MusicCorner.immersive, style: .continuous).strokeBorder(ColorTokens.line, lineWidth: 0.75) }
        .accessibilityElement(children: .contain)
    }

    private func step(_ title: String, _ symbol: String, primary: Bool = false, atlas: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(.body, weight: primary ? .heavy : .semibold))
                .padding(.horizontal, MusicSpace.lg)
                .frame(maxWidth: cls >= .medium ? nil : .infinity, minHeight: 50)
                .background(primary ? ColorTokens.accent : ColorTokens.elevated, in: LaydioCapsule())
                .foregroundStyle(primary ? ColorTokens.onAccent(ColorTokens.accent) : ColorTokens.textPrimary)
                .contentShape(LaydioCapsule())
        }
        .buttonStyle(.plain)
        .atlas(atlas)
    }
}

/// "Explore more" on touch: a short grouped list into Explore, Radio and the Library.
struct MusicHomeTouchExploreMore: View {
    let hub: MusicHub
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        VStack(alignment: .leading, spacing: MusicHomeTouchMetrics(cls: cls).headingGap) {
            MusicHomeTouchHeading(title: Localized.string("Explore more"))
            VStack(spacing: 0) {
                link(Localized.string("Explore"), "safari", .explore, "control.music.homeMoreExplore")
                Divider().overlay(ColorTokens.line).padding(.leading, 56)
                link(Localized.string("Radio"), "dot.radiowaves.left.and.right", .radio, "control.music.homeMoreRadio")
                Divider().overlay(ColorTokens.line).padding(.leading, 56)
                link(Localized.string("Your Library"), "books.vertical", .library, "control.music.homeMoreLibrary")
            }
            .background(ColorTokens.card, in: RoundedRectangle(cornerRadius: MusicCorner.panelLarge, style: .continuous))
            .frame(maxWidth: MusicHomeTouchMetrics(cls: cls).isPad ? 560 : .infinity, alignment: .leading)
        }
    }

    private func link(_ title: String, _ symbol: String, _ section: MusicSection, _ atlas: String) -> some View {
        Button { MusicDebugLog.log("home", "explore more: \(section.rawValue)"); hub.nav.select(section) } label: {
            HStack(spacing: MusicSpace.md) {
                Image(systemName: symbol).font(.body).foregroundStyle(ColorTokens.textSecondary).frame(width: 24)
                Text(verbatim: title).font(.body).foregroundStyle(ColorTokens.textPrimary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(ColorTokens.textTertiary)
            }
            .padding(.horizontal, MusicSpace.md)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .atlas(atlas)
    }
}

/// The offline or paused note, compact.
struct MusicHomeTouchNote: View {
    let symbol: String
    let text: String
    var body: some View {
        Label { Text(verbatim: text).font(.footnote) } icon: { Image(systemName: symbol).font(.footnote) }
            .foregroundStyle(ColorTokens.textSecondary)
            .padding(.horizontal, MusicSpace.md).padding(.vertical, MusicSpace.xs)
            .background(ColorTokens.elevated, in: LaydioCapsule())
            .accessibilityElement(children: .combine)
    }
}

/// A shelf that is still loading, at the touch size.
struct MusicHomeTouchShelfSkeleton: View {
    @Environment(\.musicLayoutClass) private var cls
    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        VStack(alignment: .leading, spacing: metrics.headingGap) {
            MusicSkeletonBlock(width: 180, height: 22, corner: MusicSpace.xxs)
            HStack(alignment: .top, spacing: metrics.shelfSpacing) {
                ForEach(0..<(metrics.isPad ? 6 : 3), id: \.self) { _ in MusicSkeletonCard(width: metrics.width(.standard)) }
            }
            .musicSkeletonShimmer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The first run with nothing saved: the hero and two shelves at their touch size.
struct MusicHomeTouchSkeleton: View {
    @Environment(\.musicLayoutClass) private var cls
    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        VStack(alignment: .leading, spacing: metrics.sectionGap) {
            RoundedRectangle(cornerRadius: MusicCorner.immersive, style: .continuous).fill(ColorTokens.elevated)
                .aspectRatio(metrics.isPad ? nil : 4 / 3, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(height: metrics.isPad ? metrics.heroPadHeight : nil)
                .musicSkeletonShimmer()
            MusicHomeTouchShelfSkeleton()
            MusicHomeTouchShelfSkeleton()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension MusicCoverImage {
    /// The part of a picture that stays in view when the frame crops it.
    fileprivate func anchored(_ alignment: Alignment) -> Self { var c = self; c.focus = alignment; return c }
}
#endif
