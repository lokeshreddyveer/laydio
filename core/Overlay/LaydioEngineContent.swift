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
    }

    struct LibraryAnswer: Encodable, Sendable {
        var liked: [MusicTrack], playlists: [LocalPlaylist], recent: [MusicTrack]
        var albums: [MusicAlbum], artists: [MusicArtist]
    }

    /// One entry of a mixed list. `kind` says which of the four is filled.
    struct Item: Encodable, Sendable {
        var kind: String
        var track: MusicTrack? = nil, album: MusicAlbum? = nil, artist: MusicArtist? = nil, playlist: MusicPlaylist? = nil
    }
    struct Section: Encodable, Sendable { var title: String; var items: [Item] }

    func call(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        switch method {
        case "library": break
        case "like": library.toggleLike(try need(a.track))
        case "played": library.recordPlay(try need(a.track), playedMs: a.ms ?? 0)
        case "newPlaylist": _ = library.createPlaylist(name: try need(a.name), tracks: a.track.map { [$0] } ?? [])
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
        case _ where method.hasPrefix("radio.") || method.hasPrefix("podcast.") || method.hasPrefix("explore."): return try await mediaCall(method, a)
        default: throw MusicError.unsupported(method)
        }
        // Every library method answers with the whole library, saved before it is reported.
        library.flush()
        return LibraryAnswer(liked: library.liked, playlists: library.playlists, recent: library.recent,
                             albums: library.savedAlbums, artists: library.followedArtists)
    }

    private func need<T>(_ value: T?) throws -> T {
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

    private func home() async -> [Section] {
        let providers = registry.metadata
        var found = [String: [MusicBrowseSection]]()
        await withTaskGroup(of: (String, [MusicBrowseSection]).self) { group in
            for provider in providers { group.addTask { (provider.id, (try? await provider.featured()) ?? []) } }
            for await (id, sections) in group { found[id] = sections }
        }
        var out: [Section] = []
        if !library.recent.isEmpty { out.append(Section(title: "Recently played", items: library.recent.prefix(20).map { Item(kind: "track", track: $0) })) }
        for provider in providers {
            for section in found[provider.id] ?? [] where !section.items.isEmpty {
                out.append(Section(title: "\(section.title) · \(provider.info.name)", items: section.items.prefix(20).map(item)))
            }
        }
        return out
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
