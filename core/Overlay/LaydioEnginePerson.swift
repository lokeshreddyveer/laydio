import Foundation

/// A person's page for the Android and Windows apps: the iPhone's own graph, completeness pass and page reader. The host asks once for what is
/// already known, then again with `flag` to have the outside sources fill the page in.
extension LaydioEngine {
    struct PersonRole: Encodable, Sendable { var id: String; var title: String }
    struct PersonEntry: Encodable, Sendable { var id: String; var name: String; var kind: String; var detail: String; var image: String? }
    struct PersonShelf: Encodable, Sendable { var title: String; var total: Int; var entries: [PersonEntry] }
    struct PersonAnswer: Encodable, Sendable {
        var id: String, name: String
        var otherName: String?, about: String?, image: String?
        var roles: [PersonRole]
        var role: String
        var shelves: [PersonShelf]
        /// The service's artist for this person, when they can be followed.
        var artist: MusicArtist? = nil
    }

    private static var personPass: MusicPersonCompleteness?

    private func completeness() -> MusicPersonCompleteness {
        if let kept = Self.personPass { return kept }
        let switches = MusicMetadataSwitches()
        let policy = MusicEnrichmentPolicy(consentGiven: { true }, sourceOn: { switches.isOn($0) }, kidsOrLocked: { false }, offline: { false })
        let transport = MusicGovernedTransport(governor: MusicRequestGovernor.shared, background: true, priority: .foreground)
        let resolver = MusicEntityResolver(store: MusicGraphRuntime.shared.store, sources: MusicMetadataSources.make(transport: transport, tmdb: nil), gate: policy)
        let providers = registry.metadata
        let pass = MusicPersonCompleteness(resolver: resolver, transport: transport, gate: policy,
                                           catalogue: MusicPersonCatalogueFetcher(providers: { providers }))
        Self.personPass = pass
        return pass
    }

    /// The graph's own row for a name: an exact match it already holds, else a new provisional person the sources can identify.
    private func person(named name: String) async throws -> MusicEntityID {
        let graph = MusicGraphRuntime.shared.store
        let wanted = MusicGraphText.latin(name)
        let hits = try await graph.search(name, kinds: [.person, .group], limit: 20)
        if let hit = hits.first(where: { MusicGraphText.latin($0.name) == wanted }) { return hit.id }
        let draft = MusicEntityDraft(kind: .person, name: name, externalIDs: [ExternalID(.canon, "person|" + wanted + "|" + MusicRole.performer.rawValue)], provisional: true)
        return try await graph.upsert(draft).id
    }

    func personCall(_ a: Arguments) async throws -> any Encodable & Sendable {
        let graph = MusicGraphRuntime.shared.store
        var id: MusicEntityID
        if let raw = a.id, let known = MusicEntityID(rawValue: raw) { id = known }
        else { id = try await person(named: try need(a.name)) }
        if a.flag == true { _ = await completeness().run(id) }
        id = (try? await graph.resolve(id)) ?? id
        let snapshot = try need(try await graph.entity(id))
        let header = MusicPersonHeaderData.build(snapshot: snapshot, aliases: (try? await graph.aliases(of: id)) ?? [],
                                                 externalIDs: (try? await graph.externalIDs(of: id)) ?? [])
        let reader = MusicPersonReader(store: graph, person: id)
        let summary = await reader.roleSummary()
        let view = a.mode.flatMap { MusicPersonView(rawValue: $0) }.flatMap { summary.has($0) ? $0 : nil } ?? summary.views.first?.view
        var shelves: [PersonShelf] = []
        if let view {
            shelves = try await reader.build(view).visible.map { section in
                PersonShelf(title: Self.shelfTitle(section.id), total: section.total, entries: section.entries.prefix(30).map { e in
                    var detail: [String] = []
                    if let d = e.detail, !d.isEmpty { detail.append(d) }
                    if let f = e.filmTitle, f != e.name { detail.append(f) }
                    if let y = e.year { detail.append(String(y)) }
                    if let n = e.count, n > 1 { detail.append("\(n) songs together") }
                    return PersonEntry(id: e.id.rawValue, name: e.name, kind: e.kind.slug, detail: detail.joined(separator: " · "),
                                       image: MusicPortraitRef.resolve(imageRef: e.imageRef)?.url.absoluteString)
                })
            }
        }
        // The opening of the Wikipedia article and the Wikidata portrait, from the loader the iPhone's header uses (it keeps its answers).
        // Only on the second ask, so the first paint does not wait for the network.
        let outside = a.flag == true
        let wiki = !outside ? nil : await MusicPersonWikiInfoLoader.shared.info(
            qid: header.wikidataID, tmdbID: header.tmdbPersonID, sitelinks: header.sitelinks, readingLanguages: MusicPersonNames.readerLanguages,
            transport: MusicGovernedTransport(governor: MusicRequestGovernor.shared, background: false, priority: .foreground),
            lookup: MusicPersonWikiInfoLoader.Lookup(name: header.names.display, isGroup: header.isGroup,
                                                     roleWords: MusicPersonWikiRules.roleWords(forView: view?.rawValue)))
        var image = wiki?.portraitFile.flatMap { MusicPortraitRef.resolve(imageRef: "commons:" + $0)?.url.absoluteString } ?? header.portrait?.url.absoluteString
        // A music source's picture is only trusted for a musician nobody else could identify: for an actor, a director or anyone Wikidata
        // knows, an artist of the same name is usually somebody else.
        // Follow belongs to a musical artist of a service, not to a screen or crew credit.
        let artist = outside && view != .actor && view != .director ? await providerArtist(header.names.display) : nil
        if image == nil, wiki == nil { image = artist?.thumbnails.best(minSide: 300) }
        return PersonAnswer(id: id.rawValue, name: header.names.display, otherName: header.names.otherScript,
                            about: wiki?.extract ?? header.bio?.text ?? wiki?.description ?? header.disambiguator, image: image,
                            roles: summary.views.map { PersonRole(id: $0.view.rawValue, title: Self.spaced($0.label.rawValue)) },
                            role: view?.rawValue ?? "", shelves: shelves, artist: artist)
    }

    /// The artist a music source has under this name.
    private func providerArtist(_ name: String) async -> MusicArtist? {
        for provider in registry.metadata {
            guard let hits = try? await provider.searchArtists(name, page: nil).items, let artist = MusicPersonCatalogue.pickArtist(hits, name: name) else { continue }
            return artist
        }
        return nil
    }

    /// "musicDirector" -> "Music director".
    static func spaced(_ raw: String) -> String {
        let words = raw.reduce(into: "") { $0 += $1.isUppercase ? " " + $1.lowercased() : String($1) }
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// The iPhone's section titles (`MusicPersonWording.sectionTitle`).
    private static func shelfTitle(_ id: MusicPersonSectionID) -> String {
        switch id {
        case .topSongs: "Top songs"
        case .albums: "Albums"
        case .singles: "Singles & EPs"
        case .filmSongs: "Film songs"
        case .playbackSongs: "Sung as a playback singer"
        case .collaborations: "Collaborations"
        case .popularCompositions: "Popular compositions"
        case .soundtracks: "Soundtracks"
        case .movieSoundtracks: "Movie soundtracks"
        case .songsFromMovies: "Popular songs from their movies"
        case .relatedCinema: "Related cinema"
        case .songsWritten: "Songs written"
        case .producedSongs: "Songs produced"
        case .instrumentSongs: "Recordings featuring them"
        case .conductedSongs: "Performances conducted"
        case .labelCatalogue: "Catalogue"
        case .soloCareers: "Solo work of the members"
        default: spaced(id.rawValue)
        }
    }
}
