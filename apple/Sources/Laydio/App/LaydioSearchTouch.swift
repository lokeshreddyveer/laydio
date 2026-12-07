import SwiftUI

// Search on iPhone and iPad. One field (the system search field of the Search tab), a landing page made only of what is on this device, and results that
// follow the typing: this device's music at once (offline too), the sources after a short pause, each section shown only when it has something.
// The state lives in `MusicSearchModel` (held by the hub), so the words, the chosen category, the results and the scroll place survive a trip to a
// detail page and back. The Mac keeps its own page (`MusicSearchPage`).

/// The category chips of the touch results. Presentation only: none of them asks a source again.
enum LaydioSearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all, songs, artists, composers, albums, films, playlists, podcasts, episodes, radio, library
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: Localized.string("All")
        case .songs: Localized.string("Songs")
        case .artists: Localized.string("Artists")
        case .composers: Localized.string("Composers")
        case .albums: Localized.string("Albums")
        case .films: Localized.string("Films & Soundtracks")
        case .playlists: Localized.string("Playlists")
        case .podcasts: Localized.string("Podcasts")
        case .episodes: Localized.string("Episodes")
        case .radio: Localized.string("Radio Stations")
        case .library: Localized.string("Your Library")
        }
    }

    /// All first, then only the categories that have something, in the fixed order above. A chosen chip with nothing left falls back to All.
    static func available(_ counts: [LaydioSearchFilter: Int]) -> [LaydioSearchFilter] {
        [.all] + allCases.filter { $0 != .all && (counts[$0] ?? 0) > 0 }
    }

    /// How many rows a section shows under All before its See All.
    static func preview(_ f: LaydioSearchFilter, pad: Bool) -> Int {
        switch f {
        case .songs: pad ? 8 : 5
        case .episodes: 3
        case .library: 4
        default: pad ? 10 : 8
        }
    }
}

/// The landing page's local suggestions, worked out from this device only. Pure.
enum LaydioSearchLanding {
    /// Artists the person has searched for or opened: viewed artists first, then followed artists whose names the recent searches mention, most mentioned first.
    static func frequentArtists(recents: [String], viewed: [MusicRecentlyViewed.Item], followed: [MusicArtist], limit: Int = 10) -> [MusicArtist] {
        var out: [MusicArtist] = []
        var seen = Set<String>()
        for v in viewed where v.kind == .artist {
            let parts = v.id.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, seen.insert(MusicGraphText.latin(v.title)).inserted else { continue }
            out.append(MusicArtist(id: parts[1], providerID: parts[0], name: v.title, thumbnails: v.thumbnail.map { [MusicThumbnail(url: $0)] } ?? []))
        }
        let keys = recents.map(MusicGraphText.latin)
        let counted = followed.map { a -> (MusicArtist, Int) in
            let n = MusicGraphText.latin(a.name)
            return (a, n.count < 3 ? 0 : keys.filter { $0.contains(n) || (n.contains($0) && $0.count >= 4) }.count)
        }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        for (a, _) in counted where seen.insert(MusicGraphText.latin(a.name)).inserted { out.append(a) }
        return Array(out.prefix(limit))
    }

    /// Ready-made searches (in the English words the intent reader knows, whatever the interface language) built from the languages the person listens to (stated by their sources), decades and moods. No request is made to show them.
    static func starters(languages: [MusicLanguage]) -> [String] {
        let langs = languages.filter { $0 != .latin }.prefix(3)
        var out: [String] = []
        for l in langs { out.append(l.englishName + " songs") }
        if let first = langs.first {
            out.append(first.englishName + " melodies")
            out.append("2000s " + first.englishName)
            out.append("1990s " + first.englishName)
        } else {
            out += ["1990s", "2000s", "2010s"]
        }
        return out
    }
}

#if os(iOS)

struct LaydioSearchScreen: View {
    let hub: MusicHub
    @State private var graph = MusicSearchEntityModel()
    @FocusState private var focused: Bool
    @State private var submitTaps = 0
    @Environment(\.musicLayoutClass) private var cls
    private var model: MusicSearchModel { hub.searchModel }
    private var metrics: MusicHomeTouchMetrics { MusicHomeTouchMetrics(cls: cls) }

    var body: some View {
        MusicPageColumn(spacing: metrics.sectionGap, memoryKey: model.trimmed.isEmpty ? "screen:search.touch.landing" : "screen:search.touch.results") {
            header
            if model.trimmed.isEmpty { LaydioSearchLandingView(hub: hub) }
            else { LaydioSearchResults(hub: hub, graph: graph) }
        }
        .laydioSoftTopEdge()
        .searchable(text: Bindable(hub.searchModel).query, placement: .automatic, prompt: Text(verbatim: Localized.string("Songs, artists, films, podcasts, radio")))
        .searchFocused($focused)
        .onSubmit(of: .search) { model.submit(); submitTaps += 1 }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .scrollDismissesKeyboard(.immediately)
        .sensoryFeedback(.selection, trigger: submitTaps)
        .background { shortcuts }
        .task {
            // Nothing here asks a source: the landing page is built from this device, and a restored search runs only if one was saved.
            model.liveSearch = true
            model.library = hub.library
            model.downloads = hub.downloads
            let played = hub.library.history.prefix(40).map(\.track)
            model.sessionLanguages = MusicLanguageProfile.build(from: Array(played.prefix(12))).found(minCount: 1)
            model.preferredLanguages = MusicLanguageProfile.build(from: Array(played) + hub.library.liked.prefix(300)).found(minCount: 3)
            model.restorePersisted(gated: hub.gated)
            model.resumeIfNeeded()
            await model.prepareLocalSearch()
        }
        .task(id: model.committed) {
            let q = model.intent.isNatural && !model.intent.core.isEmpty ? model.intent.core : model.committed
            graph.update(q, library: hub.library.liked.prefix(300).map(\.title))
        }
        .onChange(of: model.query) { _, _ in model.savePersisted(gated: hub.gated) }
        .onChange(of: model.touchFilter) { _, _ in model.savePersisted(gated: hub.gated) }
        .onDisappear { model.savePersisted(gated: hub.gated); model.cancel(); graph.cancel() }
        // Opened from a magnifying glass: the keyboard comes up ready, unless a search is already showing.
        .task { try? await Task.sleep(for: .milliseconds(350)); if model.trimmed.isEmpty { focused = true } }
    }

    private var header: some View {
        Text(Localized.string("Search")).font(Typography.pageTitle).foregroundStyle(ColorTokens.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Hardware keyboard: Command-F puts the cursor in the field, Escape (with the field empty) puts it away.
    private var shortcuts: some View {
        Group {
            Button("") { focused = true }.keyboardShortcut("f", modifiers: .command)
            Button("") { if model.query.isEmpty { focused = false } else { model.clearQuery() } }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}

// MARK: landing

/// What Search shows before anything is typed: recent searches, artists and things recently explored, ready-made searches and the person's own
/// artists. Everything comes from this device; nothing is fetched to draw it, and it does not repeat Explore's shelves.
struct LaydioSearchLandingView: View {
    let hub: MusicHub
    @Environment(\.musicLayoutClass) private var cls
    private var model: MusicSearchModel { hub.searchModel }

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        let recents = model.recents.chips
        let viewed = model.viewed.items.filter { $0.kind != .artist }
        let artists = LaydioSearchLanding.frequentArtists(recents: model.recents.items, viewed: model.viewed.items, followed: hub.library.followedArtists)
        let starters = LaydioSearchLanding.starters(languages: model.preferredLanguages.isEmpty ? model.sessionLanguages : model.preferredLanguages)
        if !recents.isEmpty { recentSection(recents) }
        if !artists.isEmpty {
            VStack(alignment: .leading, spacing: metrics.headingGap) {
                MusicHomeTouchHeading(title: Localized.string("Artists You Search For"))
                MusicHomeTouchRail(spacing: metrics.shelfSpacing) {
                    ForEach(artists, id: \.uid) { a in MusicCard(artist: a, hub: hub, width: metrics.width(.round)) }
                }
            }
        }
        if !viewed.isEmpty { viewedSection(viewed, metrics: metrics) }
        startersSection(starters, metrics: metrics)
        if recents.isEmpty && viewed.isEmpty && artists.isEmpty {
            Text(Localized.string("Search by song, artist, composer, singer, film, album, podcast or radio station, in any language or spelling."))
                .font(.footnote).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func recentSection(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MusicHomeTouchHeading(title: Localized.string("Recent Searches")) {
                Button(Localized.string("Clear")) { model.clearRecents() }
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.accent)
                    .frame(minHeight: MusicTokens.hitTarget)
                    .accessibilityLabel(Localized.string("Clear recent searches"))
            }
            VStack(spacing: 0) {
                ForEach(items, id: \.self) { q in
                    HStack(spacing: 12) {
                        Button { model.useRecent(q) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock.arrow.circlepath").font(.body).foregroundStyle(ColorTokens.textTertiary).accessibilityHidden(true)
                                Text(verbatim: q).font(.body).foregroundStyle(ColorTokens.textPrimary).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: MusicTokens.hitTarget).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(q).accessibilityHint(Localized.string("Searches again"))
                        Button { withAnimation(.snappy) { model.removeRecent(q) } } label: {
                            Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(ColorTokens.textTertiary)
                                .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel(Localized.string("Remove %@ from recent searches", q))
                    }
                    if q != items.last { Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 34) }
                }
            }
            Text(Localized.string("Recent searches stay on this device.")).font(.caption).foregroundStyle(ColorTokens.textTertiary)
        }
    }

    private func viewedSection(_ items: [MusicRecentlyViewed.Item], metrics: MusicHomeTouchMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.headingGap) {
            MusicHomeTouchHeading(title: Localized.string("Recently Explored")) {
                Button(Localized.string("Clear")) { model.clearViewed() }
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.accent)
                    .frame(minHeight: MusicTokens.hitTarget)
                    .accessibilityLabel(Localized.string("Clear recently viewed"))
            }
            MusicHomeTouchRail(spacing: metrics.shelfSpacing) {
                ForEach(items) { item in
                    MusicCard(title: item.title, subtitle: item.subtitle.isEmpty ? nil : item.subtitle, thumbs: item.thumbnail.map { [MusicThumbnail(url: $0)] } ?? [],
                              width: metrics.width(.standard)) { open(item) }
                        .contextMenu {
                            Button(Localized.string("Remove from Recently Viewed"), systemImage: "minus.circle") { model.removeViewed(item) }
                        }
                }
            }
        }
    }

    private func startersSection(_ words: [String], metrics: MusicHomeTouchMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.headingGap) {
            MusicHomeTouchHeading(title: Localized.string("Try Searching"), reason: Localized.string("Languages, decades and moods work in any order."))
            MusicChipFlow(spacing: 8) {
                ForEach(words, id: \.self) { w in
                    Button { model.browse(w) } label: {
                        Text(verbatim: w).font(.subheadline.weight(.medium)).foregroundStyle(ColorTokens.textPrimary)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                            .frame(minHeight: MusicTokens.hitTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(LaydioPressStyle())
                    .frame(minHeight: MusicTokens.hitTarget)
                    .accessibilityHint(Localized.string("Searches for this"))
                }
            }
        }
    }

    /// Opens what was viewed from its stored identity; a song, film or show searches its name again (nothing is guessed).
    private func open(_ item: MusicRecentlyViewed.Item) {
        let parts = item.id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { model.useRecent(item.title); return }
        switch item.kind {
        case .album: hub.open(.album(MusicAlbum(id: parts[1], providerID: parts[0], title: item.title, artists: item.subtitle.isEmpty ? [] : [MusicArtistRef(id: "", name: item.subtitle)])))
        case .artist: hub.open(.artist(MusicArtist(id: parts[1], providerID: parts[0], name: item.title)))
        case .playlist: hub.open(.playlist(MusicPlaylist(id: parts[1], providerID: parts[0], name: item.title)))
        case .song, .film, .podcast: model.useRecent(item.title)
        }
    }
}

// MARK: results

struct LaydioSearchResults: View {
    let hub: MusicHub
    let graph: MusicSearchEntityModel
    @Environment(\.musicLayoutClass) private var cls
    private var model: MusicSearchModel { hub.searchModel }
    private var podcasts: PodcastsHub { .shared }
    private var radio: LiveRadioHub { .shared }

    /// Graph rows for one shelf, without names the sources already returned.
    private func graphRows(_ filters: [MusicSearchEntityFilter]) -> [MusicSearchEntityRow] {
        guard let r = graph.result else { return [] }
        let taken = Set((model.artists.map(\.name) + model.albums.map(\.title)).map(MusicGraphText.latin))
        var seen = Set<String>()
        return filters.flatMap { r.rows($0) }.filter { !taken.contains(MusicGraphText.latin($0.title)) && seen.insert($0.id).inserted }
    }

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        let composers = graphRows([.musicDirectors, .lyricists])
        let films = graphRows([.films, .soundtracks])
        let lib = model.libraryHits
        let libraryCount = lib.tracks.count + lib.albums.count + lib.artists.count + lib.playlists.count
        let counts: [LaydioSearchFilter: Int] = [
            .songs: model.tracks.count, .artists: model.relevantArtists.count, .composers: composers.count, .albums: model.dedupedAlbums.count,
            .films: films.count, .playlists: model.dedupedPlaylists.count, .podcasts: model.podcastShows.count, .episodes: model.podcastEpisodes.count,
            .radio: model.radioStations.count, .library: libraryCount
        ]
        let available = LaydioSearchFilter.available(counts)
        let chosen = LaydioSearchFilter(rawValue: model.touchFilter).flatMap { available.contains($0) ? $0 : nil } ?? .all
        let anything = counts.values.contains { $0 > 0 }

        if let c = model.correctedTo {
            Text(Localized.string("Also showing results for “%@”", c)).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
        }
        if available.count > 1 { chips(available, chosen: chosen) }
        status(anything: anything)
        if chosen == .all {
            if let top = topCard() { top }
            section(.songs, chosen, count: counts[.songs] ?? 0) { songs(limit: LaydioSearchFilter.preview(.songs, pad: metrics.isPad)) }
            section(.library, chosen, count: libraryCount) { library(lib, all: false) }
            railSection(.artists, chosen, count: counts[.artists] ?? 0) { artists(model.relevantArtists, metrics) }
            railSection(.composers, chosen, count: composers.count) { graphTiles(composers, metrics, width: metrics.width(.round)) }
            railSection(.albums, chosen, count: counts[.albums] ?? 0) { albums(model.dedupedAlbums, metrics) }
            railSection(.films, chosen, count: films.count) { graphTiles(films, metrics, width: metrics.width(.feature)) }
            railSection(.playlists, chosen, count: counts[.playlists] ?? 0) { playlists(model.dedupedPlaylists, metrics) }
            railSection(.podcasts, chosen, count: counts[.podcasts] ?? 0) { shows(model.podcastShows, metrics) }
            section(.episodes, chosen, count: counts[.episodes] ?? 0) { episodes(limit: LaydioSearchFilter.preview(.episodes, pad: metrics.isPad)) }
            railSection(.radio, chosen, count: counts[.radio] ?? 0) { stations(model.radioStations) }
        } else {
            full(chosen, metrics: metrics, composers: composers, films: films)
        }
    }

    // MARK: status

    /// Loading, a source that did not answer, nothing found, or offline: said in words, never as an error code. Local results stay on screen in every case.
    @ViewBuilder private func status(anything: Bool) -> some View {
        switch model.state {
        case .loading? where !anything:
            VStack(alignment: .leading, spacing: 10) { ForEach(0..<6, id: \.self) { _ in MusicSkeletonRow() } }
                .musicSkeletonShimmer().accessibilityElement().accessibilityLabel(Localized.string("Loading"))
        case .loading?:
            EmptyView()
        case .failed(let message)?:
            notice(symbol: "wifi.exclamationmark", title: anything ? Localized.string("Showing what is on this device") : Localized.string("Search is unavailable right now"),
                   message: message, retry: true)
        case .loaded?:
            if !anything {
                notice(symbol: "magnifyingglass", title: Localized.string("No results for “%@”", model.committed),
                       message: model.unavailableSources > 0 ? Localized.string("Some sources did not answer. Try again in a moment.") : Localized.string("Check the spelling or try fewer words."),
                       retry: model.unavailableSources > 0)
            }
        case nil:
            if !anything && model.trimmed.count < 2 {
                Text(Localized.string("Keep typing to search your sources.")).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
            }
        }
    }

    private func notice(symbol: String, title: String, message: String, retry: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(ColorTokens.textPrimary)
            Text(message).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
            if retry {
                Button(Localized.string("Try Again")) { model.submit() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(ColorTokens.accent).frame(minHeight: MusicTokens.hitTarget)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    // MARK: chips

    private func chips(_ available: [LaydioSearchFilter], chosen: LaydioSearchFilter) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(available) { f in
                    let on = f == chosen
                    Button { withAnimation(.snappy(duration: 0.2)) { model.touchFilter = f.rawValue } } label: {
                        Text(f.title).font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Color.black : ColorTokens.textPrimary)
                            .padding(.horizontal, 14).frame(minHeight: 34)
                            .background(Capsule().fill(on ? Color.white : Color.white.opacity(0.08)))
                            .frame(minHeight: MusicTokens.hitTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: MusicTokens.hitTarget)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, MusicLayoutGrid.pageMargin(for: cls), for: .scrollContent)
        .padding(.horizontal, -MusicLayoutGrid.pageMargin(for: cls))
        .sensoryFeedback(.selection, trigger: model.touchFilter)
    }

    // MARK: sections

    @ViewBuilder private func section<C: View>(_ f: LaydioSearchFilter, _ chosen: LaydioSearchFilter, count: Int, @ViewBuilder _ content: () -> C) -> some View {
        if count > 0 {
            VStack(alignment: .leading, spacing: 10) {
                heading(f, count: count)
                content()
            }
        }
    }

    @ViewBuilder private func railSection<C: View>(_ f: LaydioSearchFilter, _ chosen: LaydioSearchFilter, count: Int, @ViewBuilder _ content: () -> C) -> some View {
        if count > 0 {
            VStack(alignment: .leading, spacing: 12) {
                heading(f, count: count)
                MusicHomeTouchRail(spacing: MusicHomeTouchMetrics(cls: cls).shelfSpacing) { content() }
            }
        }
    }

    private func heading(_ f: LaydioSearchFilter, count: Int) -> some View {
        MusicHomeTouchHeading(title: f.title) {
            if count > LaydioSearchFilter.preview(f, pad: cls >= .medium) || f == .songs && model.canLoadMore {
                Button(Localized.string("See All")) { withAnimation(.snappy(duration: 0.2)) { model.touchFilter = f.rawValue } }
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.accent)
                    .frame(minHeight: MusicTokens.hitTarget)
                    .accessibilityLabel(Localized.string("See all %@", f.title))
            }
        }
    }

    /// One category on its own: every result it has, songs and episodes as rows, the rest as a grid.
    @ViewBuilder private func full(_ f: LaydioSearchFilter, metrics: MusicHomeTouchMetrics, composers: [MusicSearchEntityRow], films: [MusicSearchEntityRow]) -> some View {
        let columns = [GridItem(.adaptive(minimum: metrics.isPad ? 160 : 140), spacing: 14, alignment: .top)]
        switch f {
        case .all: EmptyView()
        case .songs:
            songs(limit: .max)
            if model.canLoadMore || model.loadingMore {
                Button { model.loadMore() } label: {
                    if model.loadingMore { ProgressView() } else { Text(Localized.string("Load More")).font(.subheadline.weight(.semibold)) }
                }
                .frame(maxWidth: .infinity, minHeight: MusicTokens.hitTarget).foregroundStyle(ColorTokens.accent)
                .onAppear { model.loadMore() }
            }
        case .artists: LazyVGrid(columns: columns, spacing: 18) { artists(model.artists, nil) }
        case .composers: LazyVGrid(columns: columns, spacing: 18) { graphTiles(composers, nil, width: nil) }
        case .albums: LazyVGrid(columns: columns, spacing: 18) { albums(model.dedupedAlbums, nil) }
        case .films: LazyVGrid(columns: columns, spacing: 18) { graphTiles(films, nil, width: nil) }
        case .playlists: LazyVGrid(columns: columns, spacing: 18) { playlists(model.dedupedPlaylists, nil) }
        case .podcasts: LazyVGrid(columns: columns, spacing: 18) { shows(model.podcastShows, nil) }
        case .episodes: episodes(limit: .max)
        case .radio: LazyVStack(spacing: 4) { ForEach(model.radioStations) { LaydioStationRow(station: $0, radio: radio) } }
        case .library: library(model.libraryHits, all: true)
        }
    }

    // MARK: top result

    /// The single most relevant item of any type: an exact song or name first (the model's top pick, ranked by fit, never by which source answered first),
    /// else the graph's best person or film, else the best match on this device.
    private func topCard() -> AnyView? {
        if let top = model.top {
            switch top {
            case .track(let t): return AnyView(LaydioSearchTopCard(title: t.shownTitle, kind: Localized.string("Song"), detail: t.displayArtistLine, thumbs: t.thumbnails, round: false,
                                                                    primary: Localized.string("Play")) { play([t], at: 0) } open: { play([t], at: 0) })
            case .artist(let a): return AnyView(LaydioSearchTopCard(title: a.name, kind: Localized.string("Artist"), detail: nil, thumbs: MusicArtistPortrait.portraits(a.thumbnails), round: true,
                                                                     primary: nil, play: nil) { opened(.artist(a)) })
            case .album(let a): return AnyView(LaydioSearchTopCard(title: a.title, kind: MusicReleaseKind.classify(a) == .single ? Localized.string("Single") : Localized.string("Album"),
                                                                    detail: MusicHeroText.cardCredit(a.artists), thumbs: a.thumbnails, round: false, primary: nil, play: nil) { opened(.album(a)) })
            case .playlist(let p): return AnyView(LaydioSearchTopCard(title: p.name, kind: Localized.string("Playlist"), detail: p.owner, thumbs: p.thumbnails, round: false,
                                                                       primary: nil, play: nil) { opened(.playlist(p)) })
            case .user: break
            }
        }
        if let best = graph.result?.best {
            return AnyView(MusicFillTileCard(tile: MusicFillTile(entity: best.entity, kind: best.tileKind, title: best.title, subtitle: best.subtitle, imageRef: best.imageRef, role: best.role, year: nil),
                                             hub: hub, width: cls >= .medium ? 220 : 180))
        }
        if let t = model.libraryHits.tracks.first {
            return AnyView(LaydioSearchTopCard(title: t.shownTitle, kind: Localized.string("In Your Library"), detail: t.displayArtistLine, thumbs: t.thumbnails, round: false,
                                               primary: Localized.string("Play")) { play(model.libraryHits.tracks, at: 0) } open: { play(model.libraryHits.tracks, at: 0) })
        }
        return nil
    }

    // MARK: rows and tiles

    @ViewBuilder private func songs(limit: Int) -> some View {
        let list = Array(model.tracks.prefix(limit))
        let pad = cls >= .medium && limit != .max
        let columns = Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: pad ? 2 : 1)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
            ForEach(Array(list.enumerated()), id: \.element.uid) { i, t in
                MusicHomeTouchTrackRow(track: t, hub: hub, showsLike: true) { play(model.tracks, at: i) }
            }
        }
    }

    private func artists(_ list: [MusicArtist], _ metrics: MusicHomeTouchMetrics?) -> some View {
        ForEach(list.prefix(metrics == nil ? list.count : 12), id: \.uid) { a in
            MusicCard(artist: a, hub: hub, width: metrics?.width(.round)).simultaneousGesture(TapGesture().onEnded { model.rememberCurrent() })
        }
    }

    private func albums(_ list: [MusicAlbum], _ metrics: MusicHomeTouchMetrics?) -> some View {
        ForEach(list.prefix(metrics == nil ? list.count : 12), id: \.uid) { a in
            MusicCard(album: a, hub: hub, width: metrics?.width(.standard)).simultaneousGesture(TapGesture().onEnded { model.rememberCurrent() })
        }
    }

    private func playlists(_ list: [MusicPlaylist], _ metrics: MusicHomeTouchMetrics?) -> some View {
        ForEach(list.prefix(metrics == nil ? list.count : 12), id: \.uid) { p in
            MusicCard(playlist: p, hub: hub, width: metrics?.width(.standard)).simultaneousGesture(TapGesture().onEnded { model.rememberCurrent() })
        }
    }

    private func graphTiles(_ rows: [MusicSearchEntityRow], _ metrics: MusicHomeTouchMetrics?, width: CGFloat?) -> some View {
        ForEach(rows.prefix(metrics == nil ? rows.count : 12), id: \.id) { r in
            MusicFillTileCard(tile: MusicFillTile(entity: r.entity, kind: r.tileKind, title: r.title, subtitle: r.subtitle, imageRef: r.imageRef, role: r.role, year: nil),
                              hub: hub, width: width ?? MusicCardGeometry.defaultWidth)
                .simultaneousGesture(TapGesture().onEnded { model.rememberCurrent() })
        }
    }

    private func shows(_ list: [PodcastSubscription], _ metrics: MusicHomeTouchMetrics?) -> some View {
        ForEach(list.prefix(metrics == nil ? list.count : 12), id: \.feedURL) { s in
            LaydioShowTile(podcasts: podcasts, show: s, width: metrics?.width(.standard))
                .simultaneousGesture(TapGesture().onEnded { model.rememberCurrent(); hub.openPodcasts() })
        }
    }

    private func episodes(limit: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(model.podcastEpisodes.prefix(limit)) { e in
                Button { model.rememberCurrent(); hub.openPodcasts(); podcasts.open(e.show) } label: {
                    HStack(spacing: 12) {
                        ArtworkImage(url: e.show.artwork?.absoluteString, kind: .poster, contentMode: .fill, symbol: "mic.fill")
                            .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: e.title).font(.body.weight(.medium)).foregroundStyle(ColorTokens.textPrimary).lineLimit(2)
                            Text(verbatim: [e.show.title, LaydioEpisodeWords.date(e.published), e.durationMs.map { MusicSearchPodcasts.minutes($0) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Localized.string("%1$@, %2$@", e.title, e.show.title)).accessibilityHint(Localized.string("Opens the show"))
            }
        }
    }

    private func stations(_ list: [LiveStation]) -> some View {
        ForEach(list) { s in LaydioStationCard(station: s, radio: radio) }
    }

    @ViewBuilder private func library(_ hits: MusicLibrarySearch.Hits, all: Bool) -> some View {
        let tracks = all ? hits.tracks : Array(hits.tracks.prefix(LaydioSearchFilter.preview(.library, pad: cls >= .medium)))
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(tracks.enumerated()), id: \.element.uid) { i, t in
                MusicHomeTouchTrackRow(track: t, hub: hub) { play(hits.tracks, at: i) }
            }
        }
        if all {
            let metrics = MusicHomeTouchMetrics(cls: cls)
            if !hits.artists.isEmpty || !hits.albums.isEmpty || !hits.playlists.isEmpty {
                MusicHomeTouchRail(spacing: metrics.shelfSpacing) {
                    artists(hits.artists, metrics)
                    albums(hits.albums, metrics)
                    playlists(hits.playlists, metrics)
                }
            }
        }
    }

    // MARK: actions

    /// Plays from the list the person sees (the player's autoplay continues in the song's language afterwards). Browsing never touches the queue; only this does.
    private func play(_ list: [MusicTrack], at i: Int) {
        model.rememberCurrent()
        if list.indices.contains(i) { let t = list[i]; model.noteViewed(.make(track: t), gated: hub.gated) }
        hub.play(list, at: i, sourceName: Localized.string("Search"))
    }

    private func opened(_ r: MusicRoute) { model.rememberCurrent(); hub.open(r, nameSearch: model.committed) }
}

/// The top result: the artwork (round for a person), its name and kind, and Play for what plays.
struct LaydioSearchTopCard: View {
    let title: String
    let kind: String
    let detail: String?
    let thumbs: [MusicThumbnail]
    let round: Bool
    let primary: String?
    let play: (() -> Void)?
    let open: () -> Void
    @Environment(\.musicLayoutClass) private var cls
    @ScaledMetric(relativeTo: .title2) private var art: CGFloat = 104

    init(title: String, kind: String, detail: String?, thumbs: [MusicThumbnail], round: Bool, primary: String?, play: (() -> Void)?, open: @escaping () -> Void) {
        self.title = title; self.kind = kind; self.detail = detail; self.thumbs = thumbs; self.round = round; self.primary = primary; self.play = play; self.open = open
    }

    var body: some View {
        let size = min(art, cls >= .medium ? 150 : 120)
        Button(action: open) {
            HStack(spacing: 16) {
                MusicArtwork(thumbs, size: size, corner: round ? size / 2 : 12)
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Localized.string("Top Result")).font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(ColorTokens.textTertiary)
                    Text(verbatim: title).font(.title2.weight(.bold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(2)
                    Text(verbatim: [kind, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(ColorTokens.textSecondary).lineLimit(2)
                    if let primary, let play {
                        Button(action: play) {
                            Label(primary, systemImage: "play.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                                .padding(.horizontal, 16).frame(minHeight: 36).background(Capsule().fill(.white))
                                .frame(minHeight: MusicTokens.hitTarget).contentShape(Rectangle())
                        }
                        .buttonStyle(LaydioPressStyle()).padding(.top, 6)
                        .accessibilityLabel(Localized.string("Play %@", title))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.055)))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(LaydioPressStyle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Localized.string("Top result: %1$@, %2$@", title, kind))
    }
}

#endif
