import Foundation

/// Who made a song, for the Android and Windows apps: the song goes into the shared graph, the same sources the iPhone asks fill it in
/// (MusicBrainz, Wikidata, Wikipedia and the rest), and the iPhone's own credits reader and layout make the page.
extension LaydioEngine {
    struct CreditPerson: Encodable, Sendable { var name: String; var role: String }
    struct CreditList: Encodable, Sendable { var title: String; var people: [CreditPerson] }
    struct CreditsAnswer: Encodable, Sendable {
        var lists: [CreditList]
        var film: String?, album: String?
        var sources: [String]
    }

    private static var creditsStore: MusicEntityStore?

    private func entityStore() -> MusicEntityStore {
        if let kept = Self.creditsStore { return kept }
        let graph = MusicGraphRuntime.shared.store
        let store = MusicEntityStore(graph: graph)
        let switches = MusicMetadataSwitches()
        let policy = MusicEnrichmentPolicy(consentGiven: { true }, sourceOn: { switches.isOn($0) }, kidsOrLocked: { false }, offline: { false })
        let transport = MusicGovernedTransport(governor: MusicRequestGovernor.shared, background: true, priority: .foreground)
        let resolver = MusicEntityResolver(store: graph, sources: MusicMetadataSources.make(transport: transport, tmdb: nil), gate: policy)
        store.enricher = MusicGraphEnricher(resolver: resolver, credits: MusicRecordingCreditsFetcher(store: graph, youTubeMusic: nil))
        Self.creditsStore = store
        return store
    }

    func creditsCall(_ a: Arguments) async throws -> any Encodable & Sendable {
        let track = try need(a.track)
        let graph = MusicGraphRuntime.shared.store
        try await MusicCreditsAdapter.commit(MusicCreditsAdapter.batch(track: track), to: graph)
        let id = try await graph.upsert(MusicGraphAdapters.plan(for: track).primary).id
        // `flag` asks the outside sources first (slow: they are rate limited); without it the page shows what is already known at once.
        if a.flag == true { await entityStore().enrich(id).value }
        let found = try await MusicSongCreditsLoader().load(entity: id, store: graph, report: MusicSectionReporter(send: { _ in }))
        let layout = MusicCreditsLayout.make(items: found.items.compactMap { $0.base as? MusicSongCreditItem }, phase: .loaded)
        func lists(_ groups: [MusicCreditsLayout.Group], _ suffix: String) -> [CreditList] {
            groups.map { g in CreditList(title: g.group.title + suffix, people: g.rows.map { CreditPerson(name: $0.name, role: $0.roles.map { $0.rawValue.reduce(into: "") { $0 += $1.isUppercase ? " " + $1.lowercased() : String($1) } }.joined(separator: ", ")) }) }
        }
        return CreditsAnswer(lists: lists(layout.groups, "") + lists(layout.fromAlbum, " · from the album") + lists(layout.fromFilm, " · from the film"),
                             film: layout.film?.name, album: layout.album?.name, sources: layout.sources)
    }
}
