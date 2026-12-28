import Foundation

/// The language of a song when its source does not say and its title does not show it (a title in Latin letters, which is most songs): read from what the graph holds about the
/// song itself, else about the film or album it is on. Nothing here depends on a country, a language list or an artist; a song the graph knows nothing about has no language.
enum MusicGraphLanguage {
    /// The language of each track by uid (only the tracks whose language could be found). Stated language and non-Latin script come first and need no graph read.
    static func languages(of tracks: [MusicTrack], store: any MusicGraphStoring) async -> [String: MusicLanguage] {
        var out: [String: MusicLanguage] = [:]
        var needGraph: [MusicTrack] = []
        for t in tracks {
            if Task.isCancelled { break }
            if out[t.uid] != nil { continue }
            if let l = MusicLanguageDetector.language(of: t), l != .latin { out[t.uid] = l; continue }
            // A language the song's own title or album names as a label ("Album - Telugu", "Song (Tamil Version)"): one named language is the song's; two say nothing for certain.
            let named = HomeLanguageEvidence.languages(of: t)
            if named.count == 1, let l = named.first { out[t.uid] = l; continue }
            needGraph.append(t)
        }
        for (uid, l) in await fromGraph(needGraph, store: store) where out[uid] == nil { out[uid] = l }
        return out
    }

    /// The graph's answer for many songs at once, in a few round trips (the songs, then their films and albums, then the albums' films) instead of several per song.
    /// Each song takes the first language found in the same order as ever: its own, then its film, then its album, then that album's film.
    private static func fromGraph(_ tracks: [MusicTrack], store: any MusicGraphStoring) async -> [String: MusicLanguage] {
        guard !tracks.isEmpty, !Task.isCancelled else { return [:] }
        func stated(_ s: MusicEntitySnapshot?) -> MusicLanguage? { s?.lang.flatMap { MusicLanguage(stated: $0) } }
        var uniqueIDs: [String: MusicEntityID] = [:]
        for t in tracks { uniqueIDs[t.uid] = MusicEntityID.provisional(kind: .recording, providerUID: t.uid) }
        guard let own = try? await store.liveEntities(Array(uniqueIDs.values)), !own.isEmpty else { return [:] }
        let songs = Array(Set(uniqueIDs.values.compactMap { own[$0]?.id }))
        let featured = (try? await store.edges(ofEach: songs, predicate: .featuredIn, direction: .outgoing, limitEach: 4)) ?? [:]
        let onAlbum = (try? await store.edges(ofEach: songs, predicate: .trackOn, direction: .outgoing, limitEach: 4)) ?? [:]
        let albums = Array(Set(onAlbum.values.flatMap { $0 }.map(\.object)))
        let soundtrackOf = (try? await store.edges(ofEach: albums, predicate: .soundtrackOf, direction: .outgoing, limitEach: 2)) ?? [:]
        let neighbours = Set(featured.values.flatMap { $0 }.map(\.object) + albums + soundtrackOf.values.flatMap { $0 }.map(\.object))
        let named = (try? await store.liveEntities(Array(neighbours))) ?? [:]
        var out: [String: MusicLanguage] = [:]
        for t in tracks {
            guard let snap = uniqueIDs[t.uid].flatMap({ own[$0] }) else { continue }
            if let l = stated(snap) { out[t.uid] = l; continue }
            if let l = (featured[snap.id] ?? []).lazy.compactMap({ stated(named[$0.object]) }).first { out[t.uid] = l; continue }
            for e in onAlbum[snap.id] ?? [] {
                if let l = stated(named[e.object]) { out[t.uid] = l; break }
                if let l = (soundtrackOf[e.object] ?? []).lazy.compactMap({ stated(named[$0.object]) }).first { out[t.uid] = l; break }
            }
        }
        return out
    }
}
