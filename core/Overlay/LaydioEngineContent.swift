import Foundation

/// Library, browsing, lyrics and "keep playing" for the Android and Windows apps, over the same shared code the Apple apps use.
/// A host names a method and passes its arguments as JSON; the answer is JSON.
extension LaydioEngine {
    struct Arguments: Decodable, Sendable {
        var track: MusicTrack?, album: MusicAlbum?, artist: MusicArtist?, playlist: MusicPlaylist?
        var id: String?, name: String?, query: String?
        var index: Int?, ms: Int64?
        var tracks: [MusicTrack]?
        var flag: Bool?
        var mode: String?
        var to: Int?
        var bands: [Double]?
        /// The tone pad: bass then treble, each -1...1.
        var pad: [Double]?
        var password: String?
        var taste: MusicTastePrefs?
        var image: String?
        /// A podcast episode's chapters file.
        var chapters: String?
    }

    struct LibraryAnswer: Encodable, Sendable {
        var liked: [MusicTrack], playlists: [LocalPlaylist], recent: [MusicTrack]
        var albums: [MusicAlbum], artists: [MusicArtist]
    }

    /// One entry of a mixed list. `kind` says which of the four is filled.
    struct Item: Encodable, Sendable {
        var kind: String
        var track: MusicTrack? = nil, album: MusicAlbum? = nil, artist: MusicArtist? = nil, playlist: MusicPlaylist? = nil
        var mix: Mix? = nil
    }
    /// A set of songs picked for the listener (a mix, or one of their own playlists): tapping it plays the songs.
    struct Mix: Encodable, Sendable {
        var providerID = "mix"
        var id: String
        var title: String
        var subtitle: String
        var thumbnails: [MusicThumbnail]
        var tracks: [MusicTrack]
    }
    struct Section: Encodable, Sendable { var title: String; var items: [Item] }

    func call(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        switch method {
        case "library": break
        case "like": library.toggleLike(try need(a.track))
        case "played": library.recordPlay(try need(a.track), playedMs: a.ms ?? 0)
        case "newPlaylist": _ = library.createPlaylist(name: try need(a.name), tracks: a.tracks ?? a.track.map { [$0] } ?? [])
        case "addToPlaylist": _ = library.add([try need(a.track)], to: try playlistID(a))
        case "removeFromPlaylist": library.remove(at: IndexSet(integer: try need(a.index)), from: try playlistID(a))
        case "deletePlaylist": library.delete(try playlistID(a))
        case "saveAlbum": library.toggleSave(try need(a.album))
        case "follow": library.toggleFollow(try need(a.artist))
        case "home": return await home()
        case "find": return await find(try need(a.query))
        case "album":
            let album = try need(a.album)
            return try await metadata(album.providerID).albumTracks(id: album.id, page: nil).items
        case "playlist":
            let list = try need(a.playlist)
            return try await metadata(list.providerID).playlistTracks(id: list.id, page: nil).items
        case "artist": return try await artist(try need(a.artist))
        case "lyrics": return await lyrics(try need(a.track))
        case "more": return await more(try need(a.track))
        case _ where method.hasPrefix("queue."): return await queueCall(method, a)
        case "radio.station": return try await radioCall(method, a)
        case "radio.saved", "radio.remove", "radio.thumb": return try stationsCall(method, a)
        case "equalizer": return equalizerCall(a)
        case "equalizer.import": return try equalizerImportCall(a)
        case "song.credits": return try await creditsCall(a)
        case _ where method.hasPrefix("server."): return try await serverCall(method, a)
        case "person": return try await personCall(a)
        case "film": return try await filmCall(a)
        case "stats": return statsCall(a)
        case _ where method.hasPrefix("taste."): return try await tasteCall(method, a)
        case _ where method.hasPrefix("lastfm."): return try await lastFMCall(method, a)
        case _ where method.hasPrefix("listenbrainz."): return try await scrobbleCall(method, a)
        case _ where method.hasPrefix("settings."): return try await settingsCall(method, a)
        case "picture": return try await pictureCall(a)
        case "podcast.place", "podcast.places", "podcast.progress", "podcast.home", "podcast.follow", "podcast.mark", "podcast.queue", "podcast.next", "podcast.chapters": return try await podcastPlaceCall(method, a)
        case _ where method.hasPrefix("radio.") || method.hasPrefix("podcast.") || method.hasPrefix("explore."): return try await mediaCall(method, a)
        default: throw MusicError.unsupported(method)
        }
        // Every library method answers with the whole library, saved before it is reported.
        library.flush()
        return LibraryAnswer(liked: library.liked, playlists: library.playlists, recent: library.recent,
                             albums: library.savedAlbums, artists: library.followedArtists)
    }

    func need<T>(_ value: T?) throws -> T {
        guard let value else { throw MusicError.unsupported("a missing argument") }
        return value
    }

    private func playlistID(_ a: Arguments) throws -> UUID { try need(a.id.flatMap(UUID.init(uuidString:))) }

    private func metadata(_ id: String) throws -> any MusicMetadataProvider {
        try need(registry.metadata.first { $0.id == id })
    }

    func item(_ entry: MusicBrowseItem) -> Item {
        switch entry {
        case .track(let t): Item(kind: "track", track: t)
        case .album(let a): Item(kind: "album", album: a)
        case .artist(let a): Item(kind: "artist", artist: a)
        case .playlist(let p): Item(kind: "playlist", playlist: p)
        }
    }

    /// The shared Listen Now engine (`HomeEngine`) composes the shelves from the listener's own plays, likes, follows and playlists; the sources'
    /// own shelves follow, as on iPhone for a listener with little history.
    private func home() async -> [Section] {
        var out: [Section] = []
        _ = taste()   // publishes the chosen languages before anything is ranked
        var signals = HomeSignals()
        signals.history = library.history
        signals.allHistory = library.history
        signals.liked = library.liked
        signals.followed = library.followedArtists
        signals.playlists = library.playlists
        let extras = await homeExtras(history: signals.history, liked: signals.liked, followed: signals.followed)
        signals.releases = extras.releases.filter { r in !r.artists.contains { library.isBlacklisted(artist: $0) } }
        signals.genreShelves = extras.genreShelves
        signals.languageSongs = extras.languageSongs
        signals.playlistsForYou = extras.playlists
        signals.adjacent = extras.adjacent
        var ctx = HomeContext()
        ctx.seed = UInt64.random(in: 1...UInt64.max)
        let (input, context) = (signals, ctx)
        let feed = await Task.detached { HomeEngine.compose(input, ctx: context) }.value
        func mapped(_ h: HomeItem) -> Item? {
            switch h.kind {
            case .track: return h.track.map { Item(kind: "track", track: $0) }
            case .album: return h.album.map { Item(kind: "album", album: $0) }
            case .artist: return h.artist.map { Item(kind: "artist", artist: $0) }
            case .playlist:
                if let id = h.localPlaylistID, let list = library.playlists.first(where: { $0.id == id }), !list.tracks.isEmpty {
                    return Item(kind: "mix", mix: Mix(id: id.uuidString, title: h.title, subtitle: h.subtitle, thumbnails: h.thumbnails, tracks: list.tracks))
                }
                return h.playlist.map { Item(kind: "playlist", playlist: $0) }
            case .mix:
                return h.mixTracks.isEmpty ? nil : Item(kind: "mix", mix: Mix(id: h.id, title: h.title, subtitle: h.subtitle, thumbnails: h.thumbnails, tracks: h.mixTracks))
            case .entity: return nil
            }
        }
        if !feed.continueItems.isEmpty { out.append(Section(title: "Continue listening", items: feed.continueItems.compactMap(mapped))) }
        if let hero = feed.hero, let item = mapped(hero.item) { out.append(Section(title: hero.reason.isEmpty ? "Picked for you" : hero.reason, items: [item])) }
        for section in feed.sections {
            let items = section.items.compactMap(mapped)
            if !items.isEmpty { out.append(Section(title: section.title, items: Array(items.prefix(24)))) }
        }
        let providers = registry.metadata
        var found = [String: [MusicBrowseSection]]()
        await withTaskGroup(of: (String, [MusicBrowseSection]).self) { group in
            for provider in providers { group.addTask { (provider.id, (try? await provider.featured()) ?? []) } }
            for await (id, sections) in group { found[id] = sections }
        }
        if feed.sections.isEmpty, !library.recent.isEmpty { out.append(Section(title: "Recently played", items: library.recent.prefix(20).map { Item(kind: "track", track: $0) })) }
        for provider in providers {
            for section in found[provider.id] ?? [] where !section.items.isEmpty {
                out.append(Section(title: "\(section.title) · \(provider.info.name)", items: section.items.prefix(20).map(item)))
            }
        }
        return out.filter { !$0.items.isEmpty }
    }

    /// Albums and artists that match, to go with the songs from `search`.
    private func find(_ query: String) async -> [Section] {
        var albums: [Item] = [], artists: [Item] = []
        await withTaskGroup(of: ([MusicAlbum], [MusicArtist]).self) { group in
            for provider in registry.metadata {
                group.addTask {
                    async let a = try? provider.searchAlbums(query, page: nil).items
                    async let b = try? provider.searchArtists(query, page: nil).items
                    return (await a ?? [], await b ?? [])
                }
            }
            for await (a, b) in group {
                albums += a.prefix(6).map { Item(kind: "album", album: $0) }
                artists += b.prefix(4).map { Item(kind: "artist", artist: $0) }
            }
        }
        return [Section(title: "Artists", items: artists), Section(title: "Albums", items: albums)].filter { !$0.items.isEmpty }
    }

    private func artist(_ artist: MusicArtist) async throws -> [Section] {
        let overview = try await metadata(artist.providerID).artistOverview(id: artist.id)
        return [
            Section(title: "Top songs", items: overview.topTracks.map { Item(kind: "track", track: $0) }),
            Section(title: "Albums", items: overview.albums.map { Item(kind: "album", album: $0) }),
            Section(title: "Similar artists", items: overview.related.map { Item(kind: "artist", artist: $0) }),
        ].filter { !$0.items.isEmpty }
    }

    /// The first source with timed words wins; plain words are kept in case none has them.
    private func lyrics(_ track: MusicTrack) async -> MusicLyrics? {
        let request = MusicLyricsRequest.make(track: track)
        let sources: [any MusicLyricsRequestProvider] = [LRCLibProvider(), JioSaavnLyricsProvider(), BiniLyricsProvider(), KugouProvider()]
        var plain: MusicLyrics?
        for source in sources {
            guard let answer = try? await source.lyrics(for: request) else { continue }
            if !(answer.synced ?? []).isEmpty { return answer }
            if plain == nil, answer.plain != nil { plain = answer }
        }
        return plain
    }

    /// Songs to keep going with after the last one: the source's own suggestions, or else more by the same artist.
    func more(_ track: MusicTrack) async -> [MusicTrack] {
        var found: [MusicTrack] = []
        if let provider = try? metadata(track.providerID) {
            found = (try? await provider.recommendations(seedTrackIDs: [track.id], limit: 20)) ?? []
        }
        if found.isEmpty, let name = track.artists.first?.name { found = await search(name).tracks }
        return Array(found.filter { $0.uid != track.uid }.prefix(20))
    }
}
