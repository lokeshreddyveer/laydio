import Foundation

/// A person's Wikidata id, found once by the page's strict name lookup, is kept on the person (through the same resolver that every other id goes through), so the
/// next visit, the filmography, the timeline and the picture lookup all start from the id instead of each searching the name again with its own rules.
enum MusicPersonIdentityLink {
    /// Records `qid` on `person` unless it already holds a Wikidata id. Silent: the page never waits for it, and nothing is written when the resolver is not up.
    static func remember(qid: String, person: MusicEntityID, name: String, isGroup: Bool, year: Int?, hasWikidata: Bool,
                         resolver given: MusicEntityResolver? = MusicFilmGraphLink.shared.resolver) async {
        guard !hasWikidata, MusicPersonWikidataParser.isQID(qid), let resolver = given else { return }
        // A name match is not proof of identity: if another entity already holds this id, the two are not joined on the strength of a name.
        let kind: MusicEntityKind = isGroup ? .group : .person
        if let owner = try? await resolver.store.resolveAlias(for: ExternalID(.wikidata, qid), kind: kind), owner != person { return }
        // The id came from a name search, not from a Wikidata statement about this person: the batch is labelled as the app's own match, and the ownership check below keeps it from joining two people.
        var batch = MusicClaimBatch(source: .matcher, license: .cc0, retrievedAt: Date())
        let ref = MusicDraftRef.known(person)
        batch.drafts.append(MusicSourceDraft(ref, MusicEntityDraft(kind: kind, name: name, year: year, externalIDs: [ExternalID(.wikidata, qid)])))
        _ = try? await resolver.ingest(batch, bind: [ref: person])
    }
}
