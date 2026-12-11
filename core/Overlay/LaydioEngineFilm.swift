import Foundation

/// A film's page for the Android and Windows apps, read by the iPhone's film section loaders. It answers in the same shape as a person page
/// (a header and shelves), and `flag` has the outside sources fill the film in first.
extension LaydioEngine {
    /// The iPhone's film lookup (Wikidata, then the source's own names), written into the graph. Gives back the film it found, else the one asked about.
    private func identify(_ id: MusicEntityID, named: String?) async -> MusicEntityID {
        let graph = MusicGraphRuntime.shared.store
        let snapshot = try? await graph.entity(id)
        let known = (try? await graph.externalIDs(of: id)) ?? []
        if known.contains(where: { $0.scheme == .wikidata }) { return id }
        guard let name = named ?? snapshot?.name else { return id }
        let clean = MusicFilmResolver.clean(name)
        let identity = MusicFilmIdentity(title: clean.title, year: clean.year ?? snapshot?.year, language: clean.language ?? snapshot?.lang, evidence: .titlePattern)
        guard let info = await MusicFilmService(tmdb: nil).info(for: identity), let wikidata = info.wikidataID else { return id }
        let switches = MusicMetadataSwitches()
        let policy = MusicEnrichmentPolicy(consentGiven: { true }, sourceOn: { switches.isOn($0) }, kidsOrLocked: { false }, offline: { false })
        let transport = MusicGovernedTransport(governor: MusicRequestGovernor.shared, background: false, priority: .foreground)
        let resolver = MusicEntityResolver(store: graph, sources: MusicMetadataSources.make(transport: transport, tmdb: nil), gate: policy)
        _ = try? await resolver.ingest(MusicFilmGraphBridge.batch(from: info))
        return (try? await graph.candidates(for: ExternalID(.wikidata, wikidata)))?.first(where: { $0.kind == .film }) ?? id
    }

    /// When the graph has no soundtrack yet: the songs of an album a source has under the film's name. Plenty of unrelated albums share a film's
    /// name, so one counts only when the film's composer is on it; with no composer known, none is guessed.
    private func albumSongs(of film: String, composers: [String]) async -> [PersonEntry] {
        guard !composers.isEmpty else { return [] }
        let wanted = MusicGraphText.latin(film)
        for provider in registry.metadata {
            guard let albums = try? await provider.searchAlbums(film, page: nil).items else { continue }
            let named = albums.filter { MusicGraphText.latin(MusicFilmResolver.clean(MusicCreditsAdapter.filmTitle(fromAlbumTitle: $0.title) ?? $0.title).title) == wanted }
            for album in named.prefix(4) {
                guard let tracks = try? await provider.albumTracks(id: album.id, page: nil).items,
                      tracks.contains(where: { t in t.artists.contains { x in composers.contains { MusicTransliterationKey.sameKey(x.name, $0) } } }) else { continue }
                return tracks.map { t in
                    PersonEntry(id: t.uid, name: t.title, kind: "recording", detail: t.artists.map(\.name).joined(separator: ", "), image: t.thumbnails.best(minSide: 150))
                }
            }
        }
        return []
    }

    func filmCall(_ a: Arguments) async throws -> any Encodable & Sendable {
        let graph = MusicGraphRuntime.shared.store
        var id: MusicEntityID
        if let raw = a.id, let known = MusicEntityID(rawValue: raw) { id = known }
        else {
            // Sources name a film after its album ("RRR - Telugu"); the iPhone's rule takes the language and year off first.
            let title = MusicFilmResolver.clean(try need(a.name)).title
            let wanted = MusicGraphText.latin(title)
            let hits = try await graph.search(title, kinds: [.film], limit: 20)
            if let hit = hits.first(where: { MusicGraphText.latin($0.name) == wanted }) { id = hit.id }
            else { id = try await graph.upsert(MusicEntityDraft(kind: .film, name: title, externalIDs: [ExternalID(.canon, "film|" + wanted)], provisional: true)).id }
        }
        if a.flag == true {
            id = await identify(id, named: a.name)
            await entityStore().enrich(id).value
        }
        id = (try? await graph.resolve(id)) ?? id

        let o = try need(try await MusicFilmGraphReading.overview(film: id, store: graph))
        let albums = (try? await MusicFilmGraphReading.soundtrackAlbums(film: id, store: graph)) ?? []
        let songs = (try? await MusicFilmGraphReading.songs(albums: albums, store: graph, report: { @Sendable _ in })) ?? []
        let cast = (try? await MusicFilmGraphReading.cast(film: id, store: graph, report: { @Sendable _ in })) ?? []
        let crew = (try? await MusicFilmGraphReading.crew(film: id, store: graph)) ?? []
        let related = (try? await MusicFilmRelatedReading.related(film: id, store: graph)) ?? []

        func picture(_ ref: String?) -> String? { MusicPortraitRef.resolve(imageRef: ref)?.url.absoluteString }
        func shelf(_ title: String, _ entries: [PersonEntry]) -> PersonShelf? {
            entries.isEmpty ? nil : PersonShelf(title: title, total: entries.count, entries: Array(entries.prefix(30)))
        }
        var songEntries = songs.map { s in
            PersonEntry(id: s.recording.rawValue, name: s.title, kind: "recording", detail: s.singers.map(\.name).joined(separator: ", "), image: picture(s.imageRef))
        }
        if songEntries.isEmpty, a.flag == true {
            songEntries = await albumSongs(of: o.title, composers: crew.filter { $0.role == .composer || $0.role == .musicDirector }.flatMap { $0.people.map(\.name) })
        }
        let shelves = [
            shelf("Songs", songEntries),
            shelf("Soundtracks", albums.map { x in
                PersonEntry(id: x.album.rawValue, name: x.name, kind: "album", detail: x.year.map(String.init) ?? "", image: picture(x.imageRef))
            }),
            shelf("Cast", cast.map { p in
                PersonEntry(id: p.person.rawValue, name: p.name, kind: p.person.kind.slug, detail: p.character ?? "", image: picture(p.imageRef))
            }),
            shelf("Crew", crew.flatMap { c in
                c.people.map { p in PersonEntry(id: p.person.rawValue, name: p.name, kind: p.person.kind.slug, detail: p.job ?? Self.spaced(c.role.rawValue), image: picture(p.imageRef)) }
            }),
            shelf("Related films", related.map { f in
                PersonEntry(id: f.film.rawValue, name: f.name, kind: "film", detail: f.year.map(String.init) ?? "", image: picture(f.imageRef))
            }),
        ].compactMap { $0 }

        var facts: [String] = []
        if let y = o.year { facts.append(String(y)) }
        facts += o.languages
        if let m = o.runtimeMinutes { facts.append("\(m) min") }
        return PersonAnswer(id: id.rawValue, name: o.title, otherName: facts.isEmpty ? nil : facts.joined(separator: " · "),
                            about: o.synopsis ?? o.description, image: picture(o.imageRef) ?? albums.lazy.compactMap { picture($0.imageRef) }.first,
                            roles: [], role: "", shelves: shelves)
    }
}
