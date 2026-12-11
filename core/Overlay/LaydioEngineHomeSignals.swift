import Foundation

/// The parts of Listen Now that need the network: new releases from the artists the person follows or plays, "More <genre>" shelves, songs in
/// their languages and playlists with their artists. The same questions the iPhone asks (`MusicHomeSignalLoader`), asked of the engine's sources.
extension LaydioEngine {
    struct HomeExtras: Sendable {
        var releases: [MusicAlbum] = []
        var genreShelves: [HomeSection] = []
        var languageSongs: [String: [HomeItem]] = [:]
        var playlists: [HomeItem] = []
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
        let found = await HomeExtras(releases: releases, genreShelves: genres, languageSongs: languages, playlists: playlists)
        if !found.releases.isEmpty || !found.genreShelves.isEmpty || !found.languageSongs.isEmpty || !found.playlists.isEmpty { Self.extrasKept = (key, Date(), found) }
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
