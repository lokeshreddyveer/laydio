import Foundation

/// Seeded stations (the iPhone's Radio) for the Android and Windows apps: the same seeds, modes, scoring and spacing rules (`RadioSelector`),
/// over the engine's own sources and library. The app keeps the station going by asking again with what is already queued.
extension LaydioEngine {
    struct StationAnswer: Encodable, Sendable { var id: String, name: String, seed: String, mode: String, tracks: [MusicTrack] }

    func radioCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        guard method == "radio.station" else { throw MusicError.unsupported(method) }
        var shelf = LaydioStationShelf.load()
        // `id` plays a station the listener already has (or refills the playing one); otherwise a new one is made from the seed.
        let station: RadioStation
        if let id = a.id, let saved = shelf.stations.first(where: { $0.id == id }) { station = shelf.use(saved) }
        else {
            let mode = a.mode.flatMap(RadioMode.init(rawValue:)) ?? .mixed
            let seed = try await radioSeed(a)
            // The shelf is read again: a thumb may have arrived while the seed was being found.
            shelf = LaydioStationShelf.load()
            station = shelf.use(RadioStation(name: String(format: "%@ Radio", seed.name), seeds: [seed], mode: mode))
        }
        shelf.save()
        let mode = station.mode
        let seed = try need(station.seeds.first)
        var candidates = await radioCandidates(for: seed, mode: mode)
        var context = RadioPickContext(station: station)
        let history = library.history.prefix(2000).map(\.track)
        context.familiarUIDs = Set(history.map(\.uid)).union(library.liked.map(\.uid))
        let prefs = taste()
        context.familiarArtists = Set(history.flatMap { MusicAutoplaySelector.artistKeys($0) }).union(prefs.artists.map { $0.id.isEmpty ? MusicEndlessSource.normalise($0.name) : $0.id })
        // A genre marked "not for me" in setup is left out; songs matching what was liked move up within their source.
        if !prefs.dislikedGenres.isEmpty { context.allow = { !prefs.dislikesGenre($0) } }
        context.blocked = Set(library.blacklist)
        context.tired = shelf.tired
        let queued = a.tracks ?? []
        context.queuedUIDs = Set(queued.map(\.uid))
        context.queuedKeys = Set(queued.map { MusicAutoplaySelector.versionKey($0) })
        context.tailArtists = queued.suffix(RadioSpacing.maxRun + 3).map { MusicAutoplaySelector.artistKeys($0) }
        // As on iPhone: the library (which works offline) is asked only when the sources could not give enough songs to play.
        if RadioSelector.eligible(candidates, context: context).count < 12, let anchor = candidates.first?.track ?? seed.track {
            let pool = Array((library.liked + library.recent).prefix(400))
            var request = MusicAutoplayRequest(seed: anchor)
            request.want = 20
            let near = await MusicLocalAffinitySource(library: { pool }).candidates(for: request)
                .map { RadioCandidate(track: $0.track, source: .local, rank: $0.rank, reason: $0.reason) }
            candidates = RadioPool.merge([candidates, near])
        }
        if !prefs.isEmpty { candidates = candidates.map { var c = $0; c.rank = max(0, c.rank - prefs.matches(c.track) * 4); return c } }
        let picks = RadioSelector.select(candidates, context: context, want: a.to ?? 15)
        return StationAnswer(id: station.id, name: station.name, seed: seed.id, mode: mode.rawValue, tracks: picks.map(\.track))
    }

    /// The seed from what the app sends: a song, an artist, or words (an artist or song the source knows by that name, else a mood or genre).
    private func radioSeed(_ a: Arguments) async throws -> RadioSeed {
        if let t = a.track { return .song(t) }
        if let artist = a.artist { return .artist(artist) }
        let text = (a.query ?? a.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw MusicError.notFound }
        if let l = RadioSeedWords.language(in: text) { return .language(key: l.rawValue, name: l.englishName) }
        if let p = registry.activeMetadata {
            let typed = MusicCategory.normalise(text)
            if let artist = (try? await p.searchArtists(text, page: nil))?.items.first(where: { RadioSeedWords.matches(artist: $0.name, typed: text) && !MusicCompilationArtist.isCompilation($0.name) }) { return .artist(artist) }
            if let song = (try? await p.searchTracks(text, page: nil))?.items.first(where: { MusicCategory.normalise($0.title) == typed && $0.isPodcast != true }) { return .song(song) }
        }
        return .mood(RadioSeedWords.display(text))
    }

    /// Songs for one seed from the sources, as `RadioAdapters.provider` finds them on the iPhone.
    private func radioCandidates(for seed: RadioSeed, mode: RadioMode) async -> [RadioCandidate] {
        var out: [RadioCandidate] = []
        func more(from t: MusicTrack, limit: Int, rank: Int) async -> [RadioCandidate] {
            guard let p = registry.metadataProvider(id: t.providerID), let found = try? await p.recommendations(seedTrackIDs: [t.id], limit: limit) else { return [] }
            return found.enumerated().map { RadioCandidate(track: $1, source: .provider, rank: rank + $0, reason: MusicAutoplayReason(.radio, t.title)) }
        }
        switch seed.kind {
        case .song:
            guard let t = seed.track else { return [] }
            out.append(RadioCandidate(track: t, source: .provider, rank: 0, reason: MusicAutoplayReason(.radio, t.title), fromSeed: true))
            out += await more(from: t, limit: 30, rank: 1)
        case .artist:
            guard let a = seed.artist, let p = registry.metadataProvider(id: a.providerID) else { return [] }
            let top = (try? await p.artistTopTracks(id: a.id)) ?? []
            for (i, t) in top.enumerated() { out.append(RadioCandidate(track: t, source: .provider, rank: i, reason: MusicAutoplayReason(.artist, a.name), fromSeed: true)) }
            if let first = top.first { out += await more(from: first, limit: 30, rank: 20) }
            if mode == .newlyReleased || mode == .deepCuts, let page = try? await p.artistAlbums(id: a.id, page: nil) {
                let dated = page.items.filter { ($0.releaseDate ?? "").count >= 4 }.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }
                let chosen = mode == .newlyReleased ? Array(dated.prefix(3)) : Array(dated.dropFirst(1).prefix(3))
                var rank = 5
                for album in chosen {
                    guard let tracks = try? await p.albumTracks(id: album.id, page: nil) else { continue }
                    let ref = MusicAlbumRef(id: album.id, title: album.title, artists: album.artists, thumbnails: album.thumbnails, releaseDate: album.releaseDate)
                    for var t in tracks.items.prefix(8) where t.isPodcast != true {
                        if t.album == nil { t.album = ref } else if t.album?.releaseDate == nil { t.album?.releaseDate = album.releaseDate }
                        out.append(RadioCandidate(track: t, source: .provider, rank: rank, reason: MusicAutoplayReason(.artist, a.name), fromSeed: true)); rank += 1
                    }
                }
            }
            var rank = 60
            for r in Array(((try? await p.relatedArtists(id: a.id)) ?? []).prefix(3)) {
                for t in ((try? await p.artistTopTracks(id: r.id)) ?? []).prefix(6) { out.append(RadioCandidate(track: t, source: .provider, rank: rank, reason: MusicAutoplayReason(.radio, a.name))); rank += 1 }
            }
        case .genre, .language, .mood:
            guard let q = seed.query ?? Optional(seed.name), let p = registry.activeMetadata else { return [] }
            var found = ((try? await p.searchTracks(q, page: nil))?.items ?? []).filter { $0.isPodcast != true }
            if let key = seed.languageKey { found = RadioSeedWords.inLanguage(found, key: key) }
            for (i, t) in found.enumerated() { out.append(RadioCandidate(track: t, source: .provider, rank: i, reason: MusicAutoplayReason(.radio, seed.name), fromSeed: true)) }
            for t in found.prefix(2) { out += await more(from: t, limit: 15, rank: 30) }
        }
        return out
    }
}
