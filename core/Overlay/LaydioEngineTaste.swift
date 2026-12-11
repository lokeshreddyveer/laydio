import Foundation

/// The first-run "tell Music what you like" choices for the Android and Windows apps: the iPhone's preferences (`MusicTastePrefs`), its genre
/// list and its artist suggestions. The choices are kept in a file and shape Radio exactly as on iPhone.
extension LaydioEngine {
    struct LanguageChoice: Encodable, Sendable { var id: String, name: String }
    struct TasteAnswer: Encodable, Sendable { var offer: Bool, languages: [LanguageChoice], genres: [String], prefs: MusicTastePrefs }

    private static var tasteFile: URL { MusicStorage.subfolder("Taste").appendingPathComponent("prefs.json") }
    private static var tasteRead = false

    /// The saved choices, read from the file the first time they are asked for.
    func taste() -> MusicTastePrefs {
        if !Self.tasteRead {
            Self.tasteRead = true
            if let d = try? Data(contentsOf: Self.tasteFile), let saved = try? JSONDecoder().decode(MusicTastePrefs.self, from: d) {
                MusicTastePreferences.shared.update { $0 = saved }
            }
        }
        return MusicTastePreferences.shared.prefs
    }

    func tasteCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        switch method {
        case "taste.get":
            let prefs = taste()
            let offer = MusicSetupGate.offer(setupDone: false, cardDismissed: false, prefs: prefs, plays: library.history.count, likes: library.liked.count) == .fullFlow
            return TasteAnswer(offer: offer, languages: MusicLanguage.allCases.filter { $0 != .latin }.map { LanguageChoice(id: $0.rawValue, name: $0.englishName) },
                               genres: MusicSetupFlow.genreVocabulary, prefs: prefs)
        case "taste.save":
            let chosen = try need(a.taste)
            _ = taste()
            MusicTastePreferences.shared.update { $0 = chosen }
            try FileManager.default.createDirectory(at: Self.tasteFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(chosen).write(to: Self.tasteFile, options: .atomic)
            return try await tasteCall("taste.get", a)
        case "taste.artists":
            let q = (a.query ?? "").trimmingCharacters(in: .whitespaces)
            if q.count >= 2 {
                guard let p = registry.activeMetadata else { return [Item]() }
                return try await p.searchArtists(q, page: nil).items.prefix(12).map { Item(kind: "artist", artist: $0) }
            }
            return await suggestedArtists(for: a.taste?.languageSet ?? []).map { Item(kind: "artist", artist: $0) }
        default: throw MusicError.unsupported(method)
        }
    }

    /// As the iPhone's setup does: the artists of the songs the discovery sources list for the languages, else of the active source's "<language> songs".
    private func suggestedArtists(for languages: Set<MusicLanguage>) async -> [MusicArtist] {
        let wanted = Array(languages.sorted { $0.rawValue < $1.rawValue }.prefix(3))
        guard !wanted.isEmpty else { return [] }
        var tracks: [MusicTrack] = []
        for p in registry.discovery {
            guard let d = p as? any MusicLanguageDiscovery else { continue }
            let sections = (try? await d.featured(region: "in", languages: wanted)) ?? []
            for s in sections { for item in s.items { if case .track(let t) = item { tracks.append(t) } } }
        }
        if tracks.isEmpty, let provider = registry.activeMetadata {
            for language in wanted {
                let page = try? await MusicStreamResolver.withDeadline(8, { try await provider.searchTracks(language.englishName + " songs", page: nil) })
                tracks += page?.items ?? []
            }
        }
        let known = Set(library.followedArtists.map { MusicText.normalize($0.name) })
        return MusicSetupFlow.suggestedArtists(fromTracks: tracks, excluding: known).filter { registry.enabled.contains($0.providerID) }
    }
}
