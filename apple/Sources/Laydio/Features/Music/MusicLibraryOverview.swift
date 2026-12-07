import SwiftUI

/// Your Library at a glance: what is pinned, what was saved last, favorite songs and artists, saved albums, playlists, downloaded and imported music. Every shelf reads data the
/// Library already holds, makes no request, and opens the same tab and scope the full list lives in. A section with nothing in it is not drawn.
struct MusicLibraryOverview: View {
    let hub: MusicHub
    let albums: [MusicAlbum]
    let artists: [MusicArtist]
    let imported: [MusicTrack]
    var showAll: (MusicLibraryTab, String?) -> Void
    @Environment(\.musicLayoutClass) private var layoutClass

    private var library: MusicLibrary { hub.library }
    /// Both are the owners' kept arrays (the same storage until the list changes), never a fresh copy per read: the shelves hold them as play queues.
    private var downloaded: [MusicTrack] { hub.downloads.doneTracks }
    private var favorites: [MusicTrack] { library.likedSongs }

    private var pinnedEntities: [MusicEntity] {
        let pins = library.pins
        let a = MusicLibraryPins.pinned(albums, kind: .album, pins: pins, key: \.uid).map(MusicEntity.album)
        let r = MusicLibraryPins.pinned(artists, kind: .artist, pins: pins, key: \.uid).map(MusicEntity.artist)
        let p = MusicLibraryPins.pinned(library.playlists.map(playlist), kind: .playlist, pins: pins, key: \.uid).map(MusicEntity.playlist)
        // One list in the person's own order, whatever the kind.
        let by = Dictionary((a + r + p).compactMap { e in MusicLibraryPins.target(e).map { (MusicLibraryPins.key($0.kind, $0.key), e) } }, uniquingKeysWith: { x, _ in x })
        return pins.compactMap { by[$0] }
    }

    private func playlist(_ p: LocalPlaylist) -> MusicPlaylist {
        MusicPlaylist(id: p.id.uuidString, providerID: MusicStatsRules.localProviderID, name: p.name, thumbnails: p.tracks.first?.thumbnails ?? [], trackCount: p.tracks.count)
    }

    private var counts: MusicLibraryOverviewSection.Counts {
        .init(pinned: pinnedEntities.count, saved: favorites.count + library.savedAlbums.count, favoriteSongs: favorites.count,
              favoriteArtists: library.followedArtists.count, savedAlbums: library.savedAlbums.count, playlists: library.playlists.count,
              downloaded: downloaded.count, imported: imported.count)
    }

    @Environment(\.musicTouchLibrary) private var touch

    var body: some View {
        #if DEBUG
        let _ = MusicBodyCounter.tick("Overview")
        #endif
        let visible = MusicLibraryOverviewSection.visible(counts)
        #if os(iOS)
        if touch { touchBody(visible) } else { desktop(visible) }
        #else
        desktop(visible)
        #endif
    }

    private func desktop(_ visible: [MusicLibraryOverviewSection]) -> some View {
        VStack(alignment: .leading, spacing: MusicSpace.lg) {
            ForEach(visible) { s in section(s) }
        }
        .atlas("control.music.libraryOverview")
    }

    @ViewBuilder private func section(_ s: MusicLibraryOverviewSection) -> some View {
        let limit = MusicLibraryOverviewSection.previewLimit
        switch s {
        case .pinned:
            shelf(s) { ForEach(pinnedEntities, id: \.key) { e in card(e) } }
                .overlay(alignment: .topTrailing) { arrange }
        case .recentlySaved:
            shelf(s) {
                ForEach(Array(library.savedAlbums.prefix(limit / 2)), id: \.uid) { MusicCard(album: $0, hub: hub) }
                ForEach(Array(favorites.prefix(limit / 2)), id: \.uid) { MusicCard(track: $0, queue: favorites, hub: hub) }
            }
        case .favoriteSongs:
            shelf(s) { ForEach(Array(favorites.prefix(limit)), id: \.uid) { MusicCard(track: $0, queue: favorites, hub: hub) } }
        case .favoriteArtists:
            shelf(s) { ForEach(Array(library.followedArtists.prefix(limit)), id: \.uid) { MusicCard(artist: $0, hub: hub) } }
        case .savedAlbums:
            shelf(s) { ForEach(Array(library.savedAlbums.prefix(limit)), id: \.uid) { MusicCard(album: $0, hub: hub) } }
        case .playlists:
            shelf(s) { ForEach(Array(library.playlists.prefix(limit))) { p in card(.playlist(playlist(p))) } }
        case .downloaded:
            shelf(s) { ForEach(Array(downloaded.prefix(limit)), id: \.uid) { MusicCard(track: $0, queue: downloaded, hub: hub) } }
        case .imported:
            shelf(s) { ForEach(Array(imported.prefix(limit)), id: \.uid) { MusicCard(track: $0, queue: imported, hub: hub) } }
        }
    }

    @ViewBuilder private func card(_ e: MusicEntity) -> some View {
        switch e {
        case .album(let a): MusicCard(album: a, hub: hub)
        case .artist(let a): MusicCard(artist: a, hub: hub)
        case .track(let t): MusicCard(track: t, hub: hub)
        case .playlist(let p):
            if p.providerID == MusicStatsRules.localProviderID, let id = UUID(uuidString: p.id) {
                MusicCard(title: p.name, subtitle: Localized.string("%d songs", p.trackCount ?? 0), thumbs: p.thumbnails, entity: e, hub: hub) { hub.open(.localPlaylist(id)) }
            } else { MusicCard(playlist: p, hub: hub) }
        }
    }

    @ViewBuilder private func shelf<C: View>(_ s: MusicLibraryOverviewSection, @ViewBuilder _ content: () -> C) -> some View {
        if let tab = s.tab {
            MusicShelf(title: s.title, content: content).onSeeAll { showAll(tab, s.scope) }
        } else {
            MusicShelf(title: s.title, content: content)
        }
    }

    /// Reorder or unpin: one menu that lists the pinned items, each with Move Earlier, Move Later and Unpin.
    private var arrange: some View {
        Menu {
            let pins = library.pins
            ForEach(Array(pins.enumerated()), id: \.element) { i, pin in
                if let name = title(for: pin) {
                    Menu(name) {
                        Button(Localized.string("Move Earlier"), systemImage: "arrow.up") { library.movePins(from: IndexSet(integer: i), to: max(0, i - 1)) }.disabled(i == 0).atlas("control.music.libraryPinEarlier")
                        Button(Localized.string("Move Later"), systemImage: "arrow.down") { library.movePins(from: IndexSet(integer: i), to: i + 2) }.disabled(i == pins.count - 1).atlas("control.music.libraryPinLater")
                        Button(Localized.string("Unpin"), systemImage: "pin.slash") { library.unpin(pin) }.atlas("control.music.libraryUnpin")
                    }
                    .atlasCovers("control.music.libraryArrange")
                }
            }
        } label: { Text(Localized.string("Arrange")).musicText(.caption) }
            .laydioBorderlessMenu().fixedSize().padding(.trailing, 70).accessibilityLabel(Localized.string("Arrange pinned items")).atlas("control.music.libraryArrange")
    }

    private func title(for pin: String) -> String? {
        guard let t = MusicLibraryPins.split(pin) else { return nil }
        switch t.kind {
        case .album: return albums.first { $0.uid == t.key }?.title
        case .artist: return artists.first { $0.uid == t.key }?.name
        case .playlist: return library.playlists.first { "local:" + $0.id.uuidString == t.key }?.name
        default: return nil
        }
    }

    // MARK: touch (iPhone and iPad)

    #if os(iOS)
    /// The same sections in the same order, each drawn for what it holds: pinned items as a tight row of small covers, saved albums as large record covers,
    /// artists as portraits, playlists with their mosaics, songs (favorites, downloaded, imported) as readable rows in columns that page sideways.
    private func touchBody(_ visible: [MusicLibraryOverviewSection]) -> some View {
        let m = MusicHomeTouchMetrics(cls: layoutClass)
        return LazyVStack(alignment: .leading, spacing: m.sectionGap) {
            ForEach(visible) { s in
                VStack(alignment: .leading, spacing: m.headingGap) {
                    MusicHomeTouchHeading(title: s.title) { touchTrailing(s) }
                    touchSection(s, metrics: m)
                }
            }
        }
        .atlas("control.music.libraryOverview")
    }

    @ViewBuilder private func touchTrailing(_ s: MusicLibraryOverviewSection) -> some View {
        HStack(spacing: MusicSpace.sm) {
            if s == .pinned { arrange.padding(.trailing, -70) }
            if let tab = s.tab {
                Button { showAll(tab, s.scope) } label: {
                    Text(Localized.string("See All")).font(.system(.subheadline, weight: .semibold)).frame(minHeight: MusicTokens.hitTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(ColorTokens.textSecondary)
                .accessibilityLabel(Text(verbatim: Localized.string("See All") + ", " + s.title)).atlas("control.music.shelfSeeAll")
            }
        }
    }

    @ViewBuilder private func touchSection(_ s: MusicLibraryOverviewSection, metrics m: MusicHomeTouchMetrics) -> some View {
        let limit = MusicLibraryOverviewSection.previewLimit
        switch s {
        case .pinned:
            MusicHomeTouchRail(spacing: m.shelfSpacing) { ForEach(pinnedEntities, id: \.key) { e in MusicLibraryPinnedTile(entity: e, hub: hub) } }
        case .recentlySaved:
            MusicHomeTouchRail(spacing: m.shelfSpacing) {
                ForEach(Array(library.savedAlbums.prefix(limit / 2)), id: \.uid) { MusicCard(album: $0, hub: hub, width: m.width(.standard)) }
                ForEach(Array(favorites.prefix(limit / 2)), id: \.uid) { MusicCard(track: $0, queue: favorites, hub: hub, width: m.width(.standard)) }
            }
        case .favoriteSongs:
            songPages(Array(favorites.prefix(limit)), queue: favorites, badge: nil)
        case .favoriteArtists:
            MusicHomeTouchRail(spacing: m.shelfSpacing) { ForEach(Array(library.followedArtists.prefix(limit)), id: \.uid) { MusicCard(artist: $0, hub: hub, width: m.width(.round)) } }
        case .savedAlbums:
            MusicHomeTouchRail(spacing: m.shelfSpacing) { ForEach(Array(library.savedAlbums.prefix(limit)), id: \.uid) { MusicCard(album: $0, hub: hub, width: m.width(.feature)) } }
        case .playlists:
            MusicHomeTouchRail(spacing: m.shelfSpacing) {
                ForEach(Array(library.playlists.prefix(limit))) { p in
                    let e = MusicEntity.playlist(playlist(p))
                    MusicCard(title: p.name, subtitle: Localized.string("%d songs", p.tracks.count), thumbs: p.tracks.first?.thumbnails ?? [], width: m.width(.standard), entity: e, hub: hub,
                              coverOverride: AnyView(MusicPlaylistCoverArt(members: p.tracks.prefix(MusicPlaylistCoverPlan.scanLimit).map(\.thumbnails), name: p.name))) { hub.open(.localPlaylist(p.id)) }
                }
            }
        case .downloaded:
            songPages(Array(downloaded.prefix(limit)), queue: downloaded, badge: .downloaded)
        case .imported:
            songPages(Array(imported.prefix(limit)), queue: imported, badge: .imported)
        }
    }

    private func songPages(_ tracks: [MusicTrack], queue: [MusicTrack], badge: MusicLibrarySongBadge?) -> some View {
        MusicLibraryTouchSongPages(tracks: tracks, hub: hub, badge: badge) { i in
            if let at = queue.firstIndex(where: { $0.uid == tracks[i].uid }) { hub.play(queue, at: at) } else { hub.play(tracks, at: i) }
        }
    }
    #endif
}
