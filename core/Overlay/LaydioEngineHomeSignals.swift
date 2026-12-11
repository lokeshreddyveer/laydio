import Foundation

/// The parts of Listen Now that need the network: new releases from the artists the person follows or plays, "More <genre>" shelves, songs in
/// their languages and playlists with their artists. The same questions the iPhone asks (`MusicHomeSignalLoader`), asked of the engine's sources.
extension LaydioEngine {
    struct HomeExtras: Sendable {
        var releases: [MusicAlbum] = []
        var genreShelves: [HomeSection] = []
        var languageSongs: [String: [HomeItem]] = [:]
        var playlists: [HomeItem] = []
        /// Related artists of two of the person's artists, with songs and albums of theirs.
        var adjacent: [HomeItem] = []
    }

    private static var extrasKept: (key: String, at: Date, extras: HomeExtras)?

    /// Kept for half an hour per taste, so coming back to Listen Now does not ask every source again.
    func homeExtras(history: [PlayRecord], liked: [MusicTrack], followed: [MusicArtist]) async -> HomeExtras {
        let taste = await Task.detached { HomeTaste.build(history: history, liked: liked, followed: followed, now: Date()) }.value
        var seeds: [MusicArtist] = []
        var seen = Set<String>()
        for f in followed where !f.id.isEmpty && seen.insert(HomeKeys.fold(f.name)).inserted { seeds.append(f) }
        for a in taste.artists where !a.ref.id.isEmpty && seen.insert(a.key).inserted { seeds.append(MusicArtist(id: a.ref.id, providerID: a.providerID, name: a.name, thumbnails: a.ref.thumbnails)) }
        seeds = Array(seeds.prefix(8))
        let key = seeds.map(\.uid).joined(separator: ",") + "|\(taste.tracks.count)|" + registry.metadata.map(\.id).joined(separator: "+")
        if let kept = Self.extrasKept, kept.key == key, Date().timeIntervalSince(kept.at) < 30 * 60 { return kept.extras }
        async let releases = newReleases(of: seeds)
        async let genres = genreShelves(taste)
        async let languages = languageSongs(taste)
        async let playlists = playlists(for: taste)
        async let adjacent = adjacentItems(taste, followed: followed)
        let found = await HomeExtras(releases: releases, genreShelves: genres, languageSongs: languages, playlists: playlists, adjacent: adjacent)
        if !found.adjacent.isEmpty || !found.releases.isEmpty || !found.genreShelves.isEmpty || !found.languageSongs.isEmpty || !found.playlists.isEmpty { Self.extrasKept = (key, Date(), found) }
        return found
    }

    private func newReleases(of seeds: [MusicArtist]) async -> [MusicAlbum] {
        let others = registry.metadata
        let pairs = seeds.compactMap { a in registry.metadataProvider(id: a.providerID).map { (a, $0) } }
        return await withTaskGroup(of: MusicAlbum?.self) { group in
            for (artist, p) in pairs { group.addTask { MusicArtistReleases.newest(await MusicArtistReleases.albums(for: artist, primary: p, extras: others, deadline: 6)) } }
            var out: [MusicAlbum] = []
            for await album in group { if let album { out.append(album) } }
            return out
        }
    }

    /// The two artists are drawn anew each time (one played more is likelier), so the shelf is not always about the same two.
    private func adjacentItems(_ taste: HomeTaste, followed: [MusicArtist]) async -> [HomeItem] {
        var seeds: [MusicArtist] = []
        var seen = Set<String>()
        for f in followed where !f.id.isEmpty && seen.insert(HomeKeys.fold(f.name)).inserted { seeds.append(f) }
        for a in taste.artists where !a.ref.id.isEmpty && seen.insert(a.key).inserted { seeds.append(MusicArtist(id: a.ref.id, providerID: a.providerID, name: a.name, thumbnails: a.ref.thumbnails)) }
        guard !seeds.isEmpty else { return [] }
        var rng = HomeRandom.child(of: UInt64.random(in: 1...UInt64.max), "adjacent-lead")
        var out: [HomeItem] = []
        for seed in HomeRandom.sample(Array(seeds.prefix(16)), count: 2, weight: { 1 + taste.artistWeight(named: $0.name) }, using: &rng) {
            out += await neighbours(of: seed, taste: taste)
        }
        var keys = Set<String>()
        return out.filter { item in
            let own = item.keys.isEmpty ? [item.id] : item.keys
            guard own.allSatisfy({ !keys.contains($0) }) else { return false }
            keys.formUnion(own)
            return true
        }
    }

    private func neighbours(of seed: MusicArtist, taste: HomeTaste) async -> [HomeItem] {
        guard let own = registry.metadataProvider(id: seed.providerID) else { return [] }
        var related = (try? await MusicStreamResolver.withDeadline(6) { try await own.relatedArtists(id: seed.id) }) ?? []
        var source = own
        // Some sources have no neighbours at all: another one that knows the same artist is asked.
        if related.isEmpty, let other = await MusicArtistReleases.related(for: seed, using: registry.metadata, deadline: 6) { related = other.artists; source = other.provider }
        let fresh = related.filter { !$0.name.isEmpty && !taste.isFamiliar(artistKey: HomeKeys.fold($0.name)) && !MusicCompilationArtist.isCompilation($0.name) }.prefix(10)
        var items = fresh.map { HomeItem.make($0).adjacent(to: seed.name) }
        for artist in fresh.prefix(4) {
            let tracks = (try? await MusicStreamResolver.withDeadline(6) { [source] in try await source.artistTopTracks(id: artist.id) }) ?? []
            items += tracks.filter { !$0.title.isEmpty && !library.isBlacklisted($0) }.prefix(3).map { HomeItem.make($0).adjacent(to: seed.name) }
        }
        for artist in fresh.prefix(3) {
            let albums = (try? await MusicStreamResolver.withDeadline(6) { [source] in try await source.artistAlbums(id: artist.id, page: nil) })?.items ?? []
            let usable = albums.filter { !$0.title.isEmpty && !$0.thumbnails.isEmpty && !$0.artists.contains { library.isBlacklisted(artist: $0) } }
            items += usable.sorted { ($0.releaseDate ?? "") > ($1.releaseDate ?? "") }.prefix(2).map { HomeItem.make($0).adjacent(to: seed.name) }
        }
        return items
    }

    private func search(_ words: String, on source: any MusicMetadataProvider) async -> [MusicTrack] {
        ((try? await MusicStreamResolver.withDeadline(6) { try await source.searchTracks(words, page: nil) })?.items ?? []).filter { $0.isPodcast != true && !$0.thumbnails.isEmpty }
    }

    private func genreShelves(_ taste: HomeTaste) async -> [HomeSection] {
        var weight: [String: Double] = [:], shown: [String: String] = [:]
        for s in taste.tracks where s.plays > 0 || s.liked {
            // A language given as a genre is left out: languages have their own shelf.
            let labels = (s.track.creditBundle?.hints?.genre ?? "").split(whereSeparator: { "/,;&".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            for g in labels where MusicLanguage(stated: g) == nil { let k = MusicText.normalize(g); weight[k, default: 0] += s.weight; shown[k] = g }
        }
        let top = weight.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(2).compactMap { shown[$0.key] }
        guard let source = registry.activeMetadata else { return [] }
        let played = Set(taste.tracks.map(\.key))
        var out: [HomeSection] = []
        for g in top {
            let items = await search(g + " songs", on: source).filter { !library.isBlacklisted($0) && !played.contains(HomeKeys.recording($0)) }.map { HomeItem.make($0) }
            guard items.count >= HomeEngine.minItems else { continue }
            out.append(HomeSection(id: "genrePicks-" + MusicLibraryFacets.foldKey(g), kind: .genrePicks, title: "More \(g)", reason: "Because you listen to \(g)", items: Array(items.prefix(16))))
        }
        return out
    }

    private func languageSongs(_ taste: HomeTaste) async -> [String: [HomeItem]] {
        guard let source = registry.activeMetadata else { return [:] }
        let top = taste.bucketShare.filter { $0.value >= 0.15 }.sorted { $0.value > $1.value }.prefix(2).compactMap { MusicLanguage(rawValue: $0.key) }.filter { $0 != .latin }
        let played = Set(taste.tracks.map(\.key))
        var out: [String: [HomeItem]] = [:]
        for language in top {
            let found = RadioSeedWords.inLanguage(await search(MusicCategoryCatalogue.languageQuery(language.englishName), on: source), key: language.rawValue)
                .filter { !library.isBlacklisted($0) && !played.contains(HomeKeys.recording($0)) }
            if !found.isEmpty { out[language.rawValue] = found.prefix(20).map { t in var i = HomeItem.make(t); i.bucket = language.rawValue; return i } }
        }
        return out
    }

    private func playlists(for taste: HomeTaste) async -> [HomeItem] {
        guard let source = registry.activeMetadata else { return [] }
        var out: [HomeItem] = []
        for seed in taste.artists.prefix(3) {
            let name = seed.name
            let found = (try? await MusicStreamResolver.withDeadline(6) { try await source.searchPlaylists(name, page: nil) })?.items ?? []
            for pl in HomePlaylists.merge([found], artist: name) where !out.contains(where: { $0.id == "playlist:" + HomeKeys.provider(pl.uid) }) {
                var item = HomeItem.make(pl)
                item.artistKey = MusicText.normalize(name)
                item.seedArtists = taste.refs(for: seed, followed: library.followedArtists)
                out.append(item)
            }
        }
        return out
    }
}
