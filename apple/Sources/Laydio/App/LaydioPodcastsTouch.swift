import SwiftUI

/// What a show page lists on touch: a filter, an order and the words typed. Pure (tested on the Mac too); computed when one of them changes, never in a row.
enum LaydioEpisodeFilter: String, CaseIterable, Identifiable, Sendable {
    case all, unplayed, inProgress, downloaded
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: Localized.string("All Episodes"); case .unplayed: Localized.string("Unplayed")
        case .inProgress: Localized.string("In Progress"); case .downloaded: Localized.string("Downloaded")
        }
    }
}

enum LaydioEpisodeSort: String, CaseIterable, Identifiable, Sendable {
    case newest, oldest, showOrder
    var id: String { rawValue }
    var title: String {
        switch self { case .newest: Localized.string("Newest First"); case .oldest: Localized.string("Oldest First"); case .showOrder: Localized.string("In Show Order") }
    }

    static func visible(_ feed: PodcastFeed, filter: LaydioEpisodeFilter, sort: LaydioEpisodeSort, query: String,
                        progress: (PodcastEpisode) -> PodcastProgress?, downloaded: (PodcastEpisode) -> Bool) -> [PodcastEpisode] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var list: [PodcastEpisode]
        switch sort {
        case .newest: list = PodcastEpisodeList.visible(feed.episodes, newestFirst: true, query: "")
        case .oldest: list = PodcastEpisodeList.visible(feed.episodes, newestFirst: false, query: "")
        case .showOrder: list = PodcastShowOrder.listening(feed)
        }
        if !q.isEmpty { list = list.filter { $0.title.lowercased().contains(q) || $0.summary.lowercased().contains(q) } }
        switch filter {
        case .all: break
        case .unplayed: list = list.filter { !(progress($0)?.played ?? false) }
        case .inProgress: list = list.filter { p in progress(p).map { !$0.played && $0.position > 10 } ?? false }
        case .downloaded: list = list.filter(downloaded)
        }
        return list
    }

    /// "S2 · E5", "E5" or nil, for a serial show's rows.
    static func number(_ e: PodcastEpisode) -> String? {
        guard let n = e.number else { return nil }
        if let s = e.season { return Localized.string("S%@ · E%@", "\(s)", "\(n)") }
        return Localized.string("E%@", "\(n)")
    }
}

#if os(iOS)

// MARK: - the Podcasts tab

/// Podcasts on iPhone and iPad: its own landing page (never the music pages restyled) and its own pages above it, on the one `PodcastsHub`.
struct LaydioPodcastsScreen: View {
    @Bindable var hub: MusicHub
    var podcasts: PodcastsHub = .shared

    var body: some View {
        Group {
            switch podcasts.nav.top {
            case .show(let s)?: LaydioPodcastShowScreen(podcasts: podcasts, show: s).id(s.id)
            case .genre(let g)?: LaydioPodcastGridPage(podcasts: podcasts, title: Localized.string(g.title), load: podcasts.genreResults.shows, retry: { podcasts.retryGenre() })
            case .language(let code)?:
                LaydioPodcastGridPage(podcasts: podcasts, title: Localized.string("Podcasts in %@", PodcastLanguages.name(code)), load: podcasts.languageShows[code] ?? .loading,
                                      note: Localized.string("Only shows whose feeds say they are in %@.", PodcastLanguages.name(code)), retry: { podcasts.loadLanguage(code) })
            case .shelf(let s)?: LaydioPodcastShelfPage(podcasts: podcasts, shelf: s)
            case nil:
                switch podcasts.nav.section {
                case .discover: LaydioPodcastsHome(hub: hub, podcasts: podcasts)
                case .following: LaydioPodcastGridPage(podcasts: podcasts, title: Localized.string("Following"), load: .loaded(podcasts.following), dots: true)
                case .recent: LaydioPodcastShelfPage(podcasts: podcasts, shelf: nil)
                case .upNext: LaydioPodcastUpNextPage(podcasts: podcasts)
                }
            }
        }
        .laydioPageTransition(returning: false)
        .onAppear { podcasts.reloadFollowing(); podcasts.loadTop(); podcasts.refreshFollowing() }
        .atlasScreen("screen.destination.podcasts")
    }
}

extension PodcastsLoad where T == PodcastCatalogResult {
    var shows: PodcastsLoad<[PodcastSubscription]> {
        switch self { case .idle: .idle; case .loading: .loading; case .failed: .failed; case .loaded(let r): .loaded(r.shows) }
    }
}

/// The landing page. Each section shows only when it has something: the person's listening first (continue, new from their shows, Up Next, downloads),
/// then discovery in their podcast languages, the charts and the categories, then history.
struct LaydioPodcastsHome: View {
    let hub: MusicHub
    let podcasts: PodcastsHub
    @State private var searching = false
    @State private var choosingLanguages = false
    @State private var languages = PodcastLanguages.chosen()
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        MusicPageColumn(spacing: metrics.sectionGap, memoryKey: "screen:podcasts.home") {
            header
            continueSection
            newSection
            upNextSection
            followingSection
            downloadedSection
            ForEach(languages, id: \.self) { code in languageSection(code) }
            topSection
            categoriesSection
            moreLanguagesSection
            recentSection
        }
        .laydioSoftTopEdge()
        .refreshable { podcasts.refreshFollowing(force: true); podcasts.loadTop(refresh: true) }
        .task(id: languages) { for c in languages { podcasts.loadLanguage(c) } }
        .sheet(isPresented: $searching) { LaydioPodcastSearchSheet(podcasts: podcasts) }
        .sheet(isPresented: $choosingLanguages, onDismiss: { languages = PodcastLanguages.chosen() }) { LaydioPodcastLanguagesSheet() }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: MusicSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Localized.string("Shows and episodes")).font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textSecondary)
                Text(Localized.string("Podcasts")).font(Typography.pageTitle).foregroundStyle(ColorTokens.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            circle("magnifyingglass", Localized.string("Search Podcasts")) { searching = true }
            Menu {
                Button(Localized.string("Podcast Languages…"), systemImage: "character.bubble") { choosingLanguages = true }
                Divider()
                LaydioPlacesMenuItems(hub: hub)
            } label: {
                Image(systemName: "ellipsis").font(.system(.body, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary)
                    .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget)
                    .contentShape(Circle())
            }
            .accessibilityLabel(Localized.string("More"))
        }
    }

    private func circle(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(.body, weight: .semibold))
                .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget)
                .contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(ColorTokens.textPrimary).accessibilityLabel(label)
    }

    private func seeAll(_ title: String, action: @escaping () -> Void) -> some View {
        Button(Localized.string("See All"), action: action)
            .font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textSecondary)
            .frame(minHeight: MusicTokens.hitTarget)
            .accessibilityLabel(Localized.string("Show all in %@", title))
    }

    // MARK: sections

    @ViewBuilder private var continueSection: some View {
        let items = podcasts.library.continueListening(limit: 12)
        if !items.isEmpty {
            let title = Localized.string("Continue Listening")
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title) { if items.count > 4 { seeAll(title) { podcasts.openShelf(.continueListening) } } }
                MusicHomeTouchRail(spacing: 12) {
                    ForEach(items, id: \.ref.itemID) { LaydioContinueCard(podcasts: podcasts, ref: $0.ref, progress: $0.progress) }
                }
            }
        }
    }

    @ViewBuilder private var newSection: some View {
        let title = Localized.string("New from Your Shows")
        switch podcasts.latest {
        case .loaded(let refs) where !refs.isEmpty:
            VStack(alignment: .leading, spacing: 4) {
                MusicHomeTouchHeading(title: title, reason: Localized.string("Unplayed episodes from the last three weeks")) {
                    if refs.count > 4 { seeAll(title) { podcasts.openShelf(.newEpisodes) } }
                }
                episodeColumns(Array(refs.prefix(cls >= .medium ? 6 : 4)))
            }
        case .loading where !podcasts.following.isEmpty:
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title)
                ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 12).fill(ColorTokens.elevated).frame(height: 88) }
            }
            .accessibilityHidden(true)
        default: EmptyView()
        }
    }

    @ViewBuilder private var upNextSection: some View {
        let queue = podcasts.library.queue
        if !queue.isEmpty {
            let title = Localized.string("Up Next")
            VStack(alignment: .leading, spacing: 4) {
                MusicHomeTouchHeading(title: title, reason: Localized.plural(queue.count, one: "%@ episode", other: "%@ episodes")) {
                    seeAll(title) { podcasts.select(.upNext) }
                }
                episodeColumns(Array(queue.prefix(3)))
            }
        }
    }

    @ViewBuilder private var followingSection: some View {
        let shows = podcasts.following
        if !shows.isEmpty {
            let title = Localized.string("Following")
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title) { if shows.count > 6 { seeAll(title) { podcasts.select(.following) } } }
                MusicHomeTouchRail(spacing: 12) {
                    ForEach(shows.sorted { podcasts.hasNew($0) && !podcasts.hasNew($1) }) { s in LaydioShowTile(podcasts: podcasts, show: s, width: cls >= .medium ? 160 : 132, dot: podcasts.hasNew(s)) }
                }
            }
        }
    }

    @ViewBuilder private var downloadedSection: some View {
        let saved = podcasts.downloads.saved
        if !saved.isEmpty {
            let title = Localized.string("Downloaded")
            VStack(alignment: .leading, spacing: 4) {
                MusicHomeTouchHeading(title: title, reason: Localized.string("Ready to play without a connection")) {
                    if saved.count > 3 { seeAll(title) { podcasts.openShelf(.downloaded) } }
                }
                episodeColumns(Array(saved.prefix(3)))
            }
        }
    }

    @ViewBuilder private func languageSection(_ code: String) -> some View {
        let name = PodcastLanguages.name(code)
        let title = Localized.string("Podcasts in %@", name)
        switch podcasts.languageShows[code] {
        case .loaded(let shows)? where !shows.isEmpty:
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title, reason: Localized.string("Shows whose feeds say they are in %@", name)) {
                    if shows.count > 6 { seeAll(title) { podcasts.openLanguage(code) } }
                }
                MusicHomeTouchRail(spacing: 12) { ForEach(shows) { LaydioShowTile(podcasts: podcasts, show: $0, width: cls >= .medium ? 160 : 132) } }
            }
        case .loading?:
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title)
                MusicHomeTouchRail(spacing: 12) { ForEach(0..<5, id: \.self) { _ in LaydioStationCardSkeleton() } }
            }
            .accessibilityHidden(true)
        default: EmptyView()
        }
    }

    @ViewBuilder private var topSection: some View {
        let code = podcasts.catalog.region.uppercased()
        let region = Locale.current.localizedString(forRegionCode: code) ?? code
        let title = Localized.string("Top Shows")
        switch podcasts.top {
        case .loaded(let r) where !r.shows.isEmpty:
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title, reason: r.stale ? Localized.string("Saved chart; couldn't update") : Localized.string("The podcast chart in %@", region))
                MusicHomeTouchRail(spacing: 12) {
                    ForEach(Array(r.shows.prefix(30).enumerated()), id: \.element.id) { i, s in LaydioShowTile(podcasts: podcasts, show: s, width: cls >= .medium ? 172 : 140, rank: i + 1) }
                }
            }
        case .loading, .idle:
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title)
                MusicHomeTouchRail(spacing: 12) { ForEach(0..<5, id: \.self) { _ in LaydioStationCardSkeleton() } }
            }
            .accessibilityHidden(true)
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                MusicHomeTouchHeading(title: title)
                HStack {
                    Text(Localized.string("The podcast directory could not be reached.")).font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                    Spacer(minLength: 0)
                    Button(Localized.string("Try Again")) { podcasts.loadTop(refresh: true) }.font(.subheadline.weight(.semibold))
                }
            }
        default: EmptyView()
        }
    }

    private var categoriesSection: some View {
        let chosen = PodcastPreferences.genres()
        let all = chosen + PodcastGenre.allCases.filter { !chosen.contains($0) }
        return VStack(alignment: .leading, spacing: 12) {
            MusicHomeTouchHeading(title: Localized.string("Categories"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: cls >= .medium ? 200 : 150), spacing: 10)], spacing: 10) {
                ForEach(all) { g in
                    Button { podcasts.openGenre(g) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: g.symbol).font(.body.weight(.semibold)).frame(width: 24)
                            Text(verbatim: Localized.string(g.title)).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 54)
                        .background(Self.tint(g).opacity(0.28), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .desktopOutline { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Self.tint(g).opacity(0.35), lineWidth: 0.75) }
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(LaydioPressStyle()).foregroundStyle(ColorTokens.textPrimary)
                }
            }
        }
    }

    private var moreLanguagesSection: some View {
        let others = PodcastLanguages.offered.filter { !languages.contains($0) }
        return VStack(alignment: .leading, spacing: 12) {
            MusicHomeTouchHeading(title: Localized.string("By Language")) {
                Button(Localized.string("Edit")) { choosingLanguages = true }
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textSecondary).frame(minHeight: MusicTokens.hitTarget)
                    .accessibilityLabel(Localized.string("Choose podcast languages"))
            }
            MusicHomeTouchRail(spacing: 8, alignment: .center) {
                ForEach(others, id: \.self) { code in
                    Button { podcasts.openLanguage(code) } label: {
                        Text(verbatim: PodcastLanguages.name(code)).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).frame(minHeight: MusicTokens.hitTarget)
                            .background(ColorTokens.elevated, in: Capsule()).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).foregroundStyle(ColorTokens.textPrimary)
                }
            }
        }
    }

    @ViewBuilder private var recentSection: some View {
        let recents = podcasts.library.recents()
        if !recents.isEmpty {
            let title = Localized.string("Recently Played")
            VStack(alignment: .leading, spacing: 4) {
                MusicHomeTouchHeading(title: title) { if recents.count > 3 { seeAll(title) { podcasts.select(.recent) } } }
                episodeColumns(Array(recents.prefix(3)))
            }
        }
    }

    /// Episode rows: one column on a phone, two on an iPad.
    @ViewBuilder private func episodeColumns(_ refs: [PodcastEpisodeRef]) -> some View {
        if cls >= .medium {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 24, alignment: .top), GridItem(.flexible(), spacing: 24, alignment: .top)], alignment: .leading, spacing: 0) {
                ForEach(refs) { LaydioEpisodeRow(podcasts: podcasts, ref: $0) }
            }
        } else {
            VStack(spacing: 0) {
                ForEach(refs) { r in
                    LaydioEpisodeRow(podcasts: podcasts, ref: r)
                    if r.id != refs.last?.id { Divider().overlay(ColorTokens.line).padding(.leading, 76) }
                }
            }
        }
    }

    static func tint(_ g: PodcastGenre) -> Color { LaydioStationLogo.hue(g.title) }
}

/// A show's cover with its title: tap opens the show; a dot marks a new episode, a number its chart place.
struct LaydioShowTile: View {
    let podcasts: PodcastsHub
    let show: PodcastSubscription
    var width: CGFloat? = 140
    var dot = false
    var rank: Int?

    var body: some View {
        Button { podcasts.open(show) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ArtworkImage(url: show.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                    .aspectRatio(1, contentMode: .fit)
                    .frame(width: width)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .desktopOutline { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75) }
                    .overlay(alignment: .topTrailing) {
                        if dot { Circle().fill(ColorTokens.accent).frame(width: 12, height: 12).overlay(Circle().strokeBorder(ColorTokens.background, lineWidth: 2)).padding(7) }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let rank { Text(verbatim: "\(rank)").font(.caption.weight(.heavy)).padding(.horizontal, 7).padding(.vertical, 2).background(.black.opacity(0.65), in: Capsule()).foregroundStyle(.white).padding(6) }
                    }
                Text(verbatim: show.title).font(.subheadline.weight(.semibold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                if !show.author.isEmpty { Text(verbatim: show.author).font(.caption).foregroundStyle(ColorTokens.textSecondary).lineLimit(1) }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(LaydioPressStyle())
        .contextMenu {
            Button(Localized.string("Open Show"), systemImage: "mic") { podcasts.open(show) }
            if podcasts.isFollowing(show) { Button(Localized.string("Unfollow"), systemImage: "minus.circle", role: .destructive) { podcasts.unfollow(show) } }
            ShareLink(item: show.feedURL) { Label(Localized.string("Share Show"), systemImage: "square.and.arrow.up") }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([rank.map { Localized.string("Number %@", "\($0)") }, show.title, show.author.isEmpty ? nil : show.author].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(dot ? Localized.string("New episode") : "")
    }
}

/// An episode begun: its cover, title and show, the time left and a bar. Tap resumes.
struct LaydioContinueCard: View {
    let podcasts: PodcastsHub
    let ref: PodcastEpisodeRef
    let progress: PodcastProgress
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let isCurrent = podcasts.player.current?.itemID == ref.itemID
        Button { isCurrent ? podcasts.player.toggle() : podcasts.player.play(ref) } label: {
            HStack(spacing: 12) {
                ArtworkImage(url: ref.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                    .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        Image(systemName: isCurrent && podcasts.player.isPlaying ? "pause.fill" : "play.fill").font(.title3.weight(.bold)).foregroundStyle(.white)
                            .shadow(radius: 6).contentTransition(.symbolEffect(.replace))
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: ref.showTitle).font(.caption.weight(.semibold)).foregroundStyle(ColorTokens.textSecondary).lineLimit(1).textCase(.uppercase)
                    Text(verbatim: ref.title).font(.subheadline.weight(.semibold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 8) {
                        ZStack(alignment: .leading) {
                            Capsule().fill(ColorTokens.textPrimary.opacity(0.15))
                            GeometryReader { g in Capsule().fill(ColorTokens.accent).frame(width: g.size.width * progress.fraction) }
                        }
                        .frame(height: 4)
                        if let w = LaydioEpisodeWords.time(progress: progress, duration: ref.duration) { Text(verbatim: w).font(.caption2.weight(.semibold)).foregroundStyle(ColorTokens.textSecondary).fixedSize() }
                    }
                }
            }
            .padding(12)
            .frame(width: cls >= .medium ? 340 : 300, alignment: .leading)
            .background(ColorTokens.elevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(LaydioPressStyle())
        .contextMenu { LaydioEpisodeMenu(podcasts: podcasts, ref: ref) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isCurrent && podcasts.player.isPlaying ? Localized.string("Pause %@", ref.title) : Localized.string("Resume %@", ref.title))
        .accessibilityValue(LaydioEpisodeWords.time(progress: progress, duration: ref.duration) ?? "")
    }
}

// MARK: - pages above the landing

/// A grid of shows (a category, a language, Following).
struct LaydioPodcastGridPage: View {
    let podcasts: PodcastsHub
    let title: String
    let load: PodcastsLoad<[PodcastSubscription]>
    var note: String?
    var dots = false
    var retry: (() -> Void)?
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        MusicPageColumn(spacing: 16, memoryKey: "screen:podcasts.grid:" + title) {
            Text(verbatim: title).font(Typography.pageTitle).accessibilityAddTraits(.isHeader)
            if let note { Text(verbatim: note).font(.footnote).foregroundStyle(ColorTokens.textSecondary) }
            switch load {
            case .loaded(let shows) where shows.isEmpty:
                ContentUnavailableView(Localized.string("No shows here yet"), systemImage: "mic", description: Text(Localized.string("Nothing matched. Try another category or language.")))
            case .loaded(let shows):
                LazyVGrid(columns: [GridItem(.adaptive(minimum: cls >= .medium ? 160 : 140), spacing: 14, alignment: .top)], alignment: .leading, spacing: 20) {
                    ForEach(shows) { s in LaydioShowTile(podcasts: podcasts, show: s, width: nil, dot: dots && podcasts.hasNew(s)) }
                }
            case .failed:
                ContentUnavailableView {
                    Label(Localized.string("The podcast directory could not be reached."), systemImage: "wifi.exclamationmark")
                } actions: { if let retry { Button(Localized.string("Try Again"), action: retry) } }
            default:
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .navigationTitle(title)
    }
}

/// Every item of a landing shelf as episode rows; nil shelf is the listening history.
struct LaydioPodcastShelfPage: View {
    let podcasts: PodcastsHub
    let shelf: PodcastShelf?

    private var title: String {
        switch shelf {
        case .newEpisodes?: Localized.string("New from Your Shows")
        case .continueListening?: Localized.string("Continue Listening")
        case .downloaded?: Localized.string("Downloaded")
        case nil: Localized.string("Recently Played")
        }
    }

    private var refs: [PodcastEpisodeRef] {
        switch shelf {
        case .newEpisodes?: if case .loaded(let r) = podcasts.latest { r } else { [] }
        case .continueListening?: podcasts.library.continueListening(limit: 60).map(\.ref)
        case .downloaded?: podcasts.downloads.saved
        case nil: podcasts.library.recents()
        }
    }

    var body: some View {
        let list = refs
        MusicPageColumn(spacing: 8, memoryKey: "screen:podcasts.shelf:" + title) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: title).font(Typography.pageTitle).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if shelf == nil, !list.isEmpty {
                    Button(Localized.string("Clear"), role: .destructive) { podcasts.library.clearRecents() }.font(.subheadline.weight(.semibold))
                }
                if shelf == .downloaded, !list.isEmpty {
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: podcasts.downloads.totalBytes, countStyle: .file)).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                }
            }
            if list.isEmpty {
                ContentUnavailableView(Localized.string("Nothing here yet"), systemImage: "mic", description: Text(Localized.string("Episodes appear here as you listen.")))
            }
            LazyVStack(spacing: 0) {
                ForEach(list) { r in
                    LaydioEpisodeRow(podcasts: podcasts, ref: r)
                    Divider().overlay(ColorTokens.line).padding(.leading, 76)
                }
            }
        }
        .navigationTitle(title)
    }
}

/// Up Next with the system list's reordering and swipe to remove.
struct LaydioPodcastUpNextPage: View {
    let podcasts: PodcastsHub
    var body: some View {
        let queue = podcasts.library.queue
        List {
            if queue.isEmpty {
                ContentUnavailableView(Localized.string("Up Next is empty"), systemImage: "text.line.first.and.arrowtriangle.forward",
                                       description: Text(Localized.string("Add episodes from a show's menu.")))
                    .listRowBackground(Color.clear)
            }
            ForEach(queue) { r in
                LaydioEpisodeRow(podcasts: podcasts, ref: r)
                    .listRowBackground(Color.clear)
                    .swipeActions { Button(Localized.string("Remove"), systemImage: "minus.circle", role: .destructive) { podcasts.library.removeFromQueue(r.itemID) } }
            }
            .onMove { podcasts.library.moveInQueue(from: $0, to: $1) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle(Localized.string("Up Next"))
        .toolbar {
            if !queue.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) { Button(Localized.string("Clear"), role: .destructive) { podcasts.library.clearQueue() } }
            }
        }
    }
}

// MARK: - search and languages

struct LaydioPodcastSearchSheet: View {
    @Bindable var podcasts: PodcastsHub
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if podcasts.searching { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if !podcasts.found.isEmpty {
                    List(podcasts.found) { s in
                        Button { podcasts.open(s); dismiss() } label: {
                            HStack(spacing: 12) {
                                ArtworkImage(url: s.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: s.title).font(.body.weight(.semibold)).lineLimit(2)
                                    if !s.author.isEmpty { Text(verbatim: s.author).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                                }
                            }
                            .frame(minHeight: 60)
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                } else if let m = podcasts.message {
                    ContentUnavailableView(Localized.string(m), systemImage: "magnifyingglass")
                } else {
                    ContentUnavailableView(Localized.string("Search Podcasts"), systemImage: "magnifyingglass",
                                           description: Text(Localized.string("Find a show by its name, or paste a feed address to follow it.")))
                }
            }
            .searchable(text: $podcasts.term, placement: .navigationBarDrawer(displayMode: .always), prompt: Localized.string("Shows or a feed address"))
            .onSubmit(of: .search) { podcasts.search() }
            .onChange(of: podcasts.nav.top) { _, top in if case .show? = top { dismiss() } }
            .navigationTitle(Localized.string("Search"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { dismiss() } } }
        }
    }
}

/// The podcast languages, chosen apart from the music languages.
struct LaydioPodcastLanguagesSheet: View {
    @State private var chosen = PodcastLanguages.chosen()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PodcastLanguages.offered, id: \.self) { code in
                        Button {
                            if let i = chosen.firstIndex(of: code) { chosen.remove(at: i) } else { chosen.append(code) }
                        } label: {
                            HStack {
                                Text(verbatim: PodcastLanguages.name(code)).foregroundStyle(ColorTokens.textPrimary)
                                Spacer()
                                if chosen.contains(code) { Image(systemName: "checkmark").foregroundStyle(ColorTokens.accent).fontWeight(.semibold) }
                            }
                        }
                        .accessibilityAddTraits(chosen.contains(code) ? .isSelected : [])
                    }
                } footer: {
                    Text(Localized.string("Podcast languages are separate from your music languages. A show appears under a language only when its feed says so."))
                }
            }
            .navigationTitle(Localized.string("Podcast Languages"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { PodcastLanguages.setChosen(chosen); dismiss() } }
                ToolbarItem(placement: .cancellationAction) { Button(Localized.string("Cancel")) { dismiss() } }
            }
            .sensoryFeedback(.selection, trigger: chosen)
        }
    }
}

// MARK: - the show page

/// A show on touch: the cinematic hero (cover, colours from it), follow and the show's settings, then every episode — filtered, sorted, searched — built
/// lazily however long the show is, and shows like it from the same category.
struct LaydioPodcastShowScreen: View {
    let podcasts: PodcastsHub
    let show: PodcastSubscription
    @State private var model: PodcastShowViewModel
    @State private var filter = LaydioEpisodeFilter.all
    @State private var sort = LaydioEpisodeSort.newest
    @State private var shown: [PodcastEpisode] = []
    @State private var expanded = false
    @State private var settings = false
    @State private var related: [PodcastSubscription] = []
    @State private var followTaps = 0
    @Environment(\.musicLayoutClass) private var cls

    init(podcasts: PodcastsHub, show: PodcastSubscription) {
        self.podcasts = podcasts; self.show = show
        _model = State(initialValue: PodcastShowViewModel(show: show))
    }

    private var artwork: URL? { model.feed?.artwork ?? show.artwork }
    private var thumbs: [MusicThumbnail] { artwork.map { [MusicThumbnail(url: $0.absoluteString, width: 600, height: 600)] } ?? [] }
    private var refilterKey: String {
        // The library's revision too: marking an episode played or keeping a place changes what Unplayed and In Progress show.
        "\(model.feed?.episodes.count ?? -1)|\(filter.rawValue)|\(sort.rawValue)|\(model.query)|\(podcasts.downloads.order.count)|\(podcasts.library.revision)"
    }

    var body: some View {
        MusicPageColumn(spacing: 22, memoryKey: "screen:podcasts.show:" + show.id) {
            hero
            episodesSection
            relatedSection
        }
        .task { await model.load(podcasts); if model.feed?.isSerial == true, sort == .newest { sort = .showOrder } }
        .task(id: refilterKey) { refilter() }
        .refreshable { await model.load(podcasts, refresh: true) }
        .sheet(isPresented: $settings) { LaydioShowSettingsSheet(podcasts: podcasts, feed: show.feedURL, title: show.title) }
        .sensoryFeedback(.success, trigger: followTaps)
    }

    private func refilter() {
        guard let feed = model.feed else { shown = []; return }
        let lib = podcasts.library, d = podcasts.downloads
        shown = LaydioEpisodeSort.visible(feed, filter: filter, sort: sort, query: model.query, progress: { lib.progress(of: $0) }, downloaded: { d.isSaved($0.itemID) })
    }

    private var heroInfo: some View {
            VStack(alignment: .leading, spacing: 8) {
                if !show.author.isEmpty || !(model.feed?.author ?? "").isEmpty {
                    Text(verbatim: show.author.isEmpty ? (model.feed?.author ?? "") : show.author).font(.headline).foregroundStyle(ColorTokens.accent).lineLimit(2)
                }
                let facts = factsLine
                if !facts.isEmpty { Text(verbatim: facts).font(.subheadline).foregroundStyle(ColorTokens.textSecondary) }
                if let summary = model.feed.map({ PodcastText.display($0.summary) }), !summary.isEmpty {
                    Text(verbatim: summary).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).lineLimit(expanded ? nil : 3).fixedSize(horizontal: false, vertical: true)
                    if summary.count > 180 {
                        Button(expanded ? Localized.string("Less") : Localized.string("More")) { withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(ColorTokens.textPrimary)
                    }
                }
            }
    }

    private var heroActions: some View {
            HStack(spacing: 10) {
                Button(action: playMain) {
                    Label(mainLabel, systemImage: "play.fill").font(.body.weight(.semibold)).padding(.horizontal, 18).frame(minHeight: 46)
                        .background(ColorTokens.accent, in: Capsule()).foregroundStyle(ColorTokens.onAccent(ColorTokens.accent))
                }
                .buttonStyle(LaydioPressStyle()).disabled(model.feed == nil)
                Button { model.toggleFollow(podcasts); followTaps += 1 } label: {
                    Label(model.following ? Localized.string("Following") : Localized.string("Follow"), systemImage: model.following ? "checkmark" : "plus")
                        .font(.body.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 46)
                        .background(ColorTokens.elevated, in: Capsule()).foregroundStyle(ColorTokens.textPrimary)
                }
                .buttonStyle(LaydioPressStyle()).disabled(model.feed == nil && !model.following)
                Spacer(minLength: 0)
                Menu {
                    Button(Localized.string("Show Settings…"), systemImage: "slider.horizontal.3") { settings = true }
                    if let latest = model.feed?.episodes.first {
                        Button(Localized.string("Download Latest Episode"), systemImage: "arrow.down.circle") { podcasts.downloads.start(ref(latest)) }
                    }
                    ShareLink(item: model.feed?.link ?? show.feedURL) { Label(Localized.string("Share Show"), systemImage: "square.and.arrow.up") }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 46, height: 46)
                        .background(ColorTokens.elevated, in: Circle()).foregroundStyle(ColorTokens.textPrimary)
                }
                .accessibilityLabel(Localized.string("More"))
            }
    }

    // MARK: hero

    private var hero: some View {
        let play: (() -> Void)? = model.feed == nil ? nil : { playMain() }
        return LaydioDetailHero(title: show.title, eyebrow: Localized.string("Podcast"), style: .square, tint: thumbs, onPlay: play) { (side: CGFloat) in
            ArtworkImage(url: artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                .frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } info: { heroInfo } actions: { heroActions }
    }

    private var factsLine: String {
        guard let f = model.feed else { return "" }
        var parts = [Localized.plural(f.episodes.count, one: "%@ episode", other: "%@ episodes")]
        if let c = f.categories.first { parts.append(Localized.string(c)) }
        if let l = f.languageCode { parts.append(PodcastLanguages.name(l)) }
        if f.isSerial { parts.append(Localized.string("Serial")) }
        return parts.joined(separator: " · ")
    }

    /// Resume the episode begun most recently; else the first unplayed in show order for a serial show; else the newest.
    private var mainEpisode: PodcastEpisode? {
        guard let f = model.feed else { return nil }
        let lib = podcasts.library
        if let begun = f.episodes.first(where: { lib.progress(of: $0).map { !$0.played && $0.position > 10 } ?? false }) { return begun }
        if f.isSerial { return PodcastShowOrder.listening(f).first { !(lib.progress(of: $0)?.played ?? false) } }
        return f.episodes.first
    }
    private var mainLabel: String {
        guard let e = mainEpisode else { return Localized.string("Play") }
        if let p = podcasts.library.progress(of: e), !p.played, p.position > 10 { return Localized.string("Resume") }
        return model.feed?.isSerial == true ? Localized.string("Play First Unplayed") : Localized.string("Play Latest")
    }
    private func playMain() { if let e = mainEpisode { podcasts.player.play(ref(e)) } }
    private func ref(_ e: PodcastEpisode) -> PodcastEpisodeRef { PodcastEpisodeRef(e, show: show, showArtwork: artwork) }

    // MARK: episodes

    @ViewBuilder private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.feed != nil {
                HStack(spacing: 10) {
                    Text(Localized.string("Episodes")).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Menu {
                        Picker(Localized.string("Show"), selection: $filter) { ForEach(LaydioEpisodeFilter.allCases) { Text(verbatim: $0.title).tag($0) } }
                        Picker(Localized.string("Order"), selection: $sort) {
                            ForEach(LaydioEpisodeSort.allCases.filter { $0 != .showOrder || model.feed?.isSerial == true }) { Text(verbatim: $0.title).tag($0) }
                        }
                    } label: {
                        Label(filter == .all ? sort.title : filter.title, systemImage: "line.3.horizontal.decrease.circle").font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(Localized.string("Filter and order episodes"))
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(ColorTokens.textSecondary)
                    TextField(Localized.string("Search episodes"), text: Bindable(model).query).submitLabel(.search)
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.foregroundStyle(ColorTokens.textSecondary)
                            .accessibilityLabel(Localized.string("Clear search"))
                    }
                }
                .padding(.horizontal, 12).frame(minHeight: 40)
                .background(ColorTokens.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                if shown.isEmpty {
                    Text(Localized.string("No episodes match.")).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).padding(.vertical, 24)
                }
                LazyVStack(spacing: 0) {
                    ForEach(shown) { e in
                        LaydioEpisodeRow(podcasts: podcasts, ref: ref(e), showsArtwork: e.artwork != nil && e.artwork != artwork, showsShow: false,
                                         numberLabel: model.feed?.isSerial == true ? LaydioEpisodeSort.number(e) : nil)
                        Divider().overlay(ColorTokens.line)
                    }
                }
            } else if model.failed {
                ContentUnavailableView {
                    Label(Localized.string("Couldn't load this show"), systemImage: "exclamationmark.triangle")
                } description: { Text(Localized.string("Check your connection and try again.")) } actions: {
                    Button(Localized.string("Try Again")) { Task { await model.load(podcasts) } }
                }
            } else {
                VStack(spacing: 10) { ForEach(0..<5, id: \.self) { _ in RoundedRectangle(cornerRadius: 12).fill(ColorTokens.elevated).frame(height: 96) } }.accessibilityHidden(true)
            }
        }
    }

    // MARK: related

    @ViewBuilder private var relatedSection: some View {
        Group {
            if !related.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MusicHomeTouchHeading(title: Localized.string("You Might Also Like"), reason: genre.map { Localized.string("Popular in %@", Localized.string($0.title)) })
                    MusicHomeTouchRail(spacing: 12) { ForEach(related) { LaydioShowTile(podcasts: podcasts, show: $0, width: cls >= .medium ? 150 : 124) } }
                }
            } else { Color.clear.frame(height: 1) }
        }
        .task(id: genre?.rawValue) { await loadRelated() }
    }

    /// The show's first category as the directory names it (only when it matches one of the directory's categories exactly).
    private var genre: PodcastGenre? {
        guard let cats = model.feed?.categories else { return nil }
        for c in cats { if let g = PodcastGenre.allCases.first(where: { $0.title.caseInsensitiveCompare(c) == .orderedSame }) { return g } }
        return nil
    }

    private func loadRelated() async {
        guard let g = genre, let r = try? await podcasts.catalog.top(genre: g, limit: 30) else { return }
        guard !Task.isCancelled else { return }
        related = Array(r.shows.filter { $0.feedURL != show.feedURL && $0.title != show.title }.prefix(16))
    }
}

/// Speed and skips for one show, as a touch form.
struct LaydioShowSettingsSheet: View {
    let podcasts: PodcastsHub
    let feed: URL
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let lib = podcasts.library
        let st = lib.settings(for: feed)
        NavigationStack {
            Form {
                Section {
                    Picker(Localized.string("Speed"), selection: Binding(get: { lib.speed(for: feed) }, set: { v in
                        var s = lib.settings(for: feed); s.speed = v; lib.setSettings(s, for: feed)
                        if podcasts.player.current?.feedURL == feed { podcasts.player.setSpeed(v) }
                    })) { ForEach(PodcastLibrary.speeds, id: \.self) { Text(verbatim: PodcastTime.speed($0)).tag($0) } }
                    Picker(Localized.string("Skip Back"), selection: Binding(get: { lib.skipBack(for: feed) }, set: { v in var s = lib.settings(for: feed); s.skipBack = v; lib.setSettings(s, for: feed) })) {
                        ForEach([10, 15, 30, 45], id: \.self) { Text(Localized.string("%@ seconds", "\($0)")).tag($0) }
                    }
                    Picker(Localized.string("Skip Forward"), selection: Binding(get: { lib.skipForward(for: feed) }, set: { v in var s = lib.settings(for: feed); s.skipForward = v; lib.setSettings(s, for: feed) })) {
                        ForEach([15, 30, 45, 60, 90], id: \.self) { Text(Localized.string("%@ seconds", "\($0)")).tag($0) }
                    }
                    Picker(Localized.string("Skip Intro"), selection: Binding(get: { st.skipIntro ?? 0 }, set: { v in var s = lib.settings(for: feed); s.skipIntro = v == 0 ? nil : v; lib.setSettings(s, for: feed) })) {
                        ForEach([0, 15, 30, 60, 90], id: \.self) { v in Text(v == 0 ? Localized.string("Off") : Localized.string("%@ seconds", "\(v)")).tag(v) }
                    }
                } header: { Text(verbatim: title) } footer: { Text(Localized.string("These apply to this show only.")) }
                Section {
                    Toggle(Localized.string("Continue with the Show's Next Episode"), isOn: Binding(get: { lib.continuesShow }, set: { lib.continuesShow = $0 }))
                } footer: {
                    Text(Localized.string("When an episode ends and Up Next is empty, the show's next unplayed episode plays. Never another show, never music."))
                }
            }
            .navigationTitle(Localized.string("Show Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

#endif
