import Foundation

/// Connects the music graph to autoplay: which graph recording a playing song is, which playable song a recommended recording is, and the sung
/// language the graph holds for a song. Everything stays on the device; the only network use is the provider's own `track(id:)` for a recommended
/// recording the person has never had, and that is bounded per minute.
actor MusicGraphAutoplayBridge {
    /// Recommended recordings resolved through the network, at most this many per minute (autoplay asks for about 15 songs at a time).
    static let networkPerMinute = 12
    static let cacheLimit = 400

    private let graph: MusicGraphRuntime
    /// The full songs the person already has (likes, history, recent plays), by uid. Refreshed from the main actor at most once a minute.
    private var known: [String: MusicTrack] = [:]
    private var knownAt = Date.distantPast
    private var resolved: [String: MusicTrack] = [:]
    private var resolvedOrder: [String] = []
    private var misses: Set<String> = []
    private var windowStart = Date.distantPast
    private var windowCount = 0

    init(graph: MusicGraphRuntime = .shared) { self.graph = graph }

    /// The source autoplay asks first (when the graph has nothing for a song it simply answers nothing). The recommender and the graph store open on
    /// the first autoplay fetch, not at launch.
    nonisolated func source() -> MusicClosureAutoplaySource {
        MusicClosureAutoplaySource(name: "graph", worksOffline: true) { [self] request in
            let graphSource = MusicGraphAutoplaySource(recommender: MusicRecommenderRuntime.shared.recommender,
                                                       seedEntity: { [self] t in await self.recording(for: t) },
                                                       playable: { [self] c in await self.playable(c) })
            return await graphSource.candidates(for: request)
        }
    }

    func recording(for t: MusicTrack) async -> MusicEntityID? {
        try? await graph.index.lookup(providerUID: t.uid, kind: .recording)
    }

    /// The sung language the graph holds for the song, or nil when it holds none.
    func language(of t: MusicTrack) async -> MusicLanguage? {
        guard let id = await recording(for: t), let snap = try? await graph.store.entity(id), let raw = snap.lang else { return nil }
        let l = MusicLanguage(stated: raw)
        return l == .latin ? nil : l
    }

    /// The playable song for a recommended recording: one of its provider copies the person already has, else one fetched from its provider.
    func playable(_ c: MusicRecCandidate) async -> MusicTrack? {
        guard c.kind == .recording else { return nil }
        guard let ids = try? await graph.store.externalIDs(of: c.id) else { return nil }
        let uids = ids.filter { $0.scheme == .provider }.map(\.value)
        guard !uids.isEmpty else { return nil }
        await refreshKnown()
        for uid in uids { if let t = known[uid] ?? resolved[uid] { return t } }
        for uid in uids where !misses.contains(uid) {
            guard spendNetwork(), let t = await fetch(uid: uid) else { continue }
            remember(t, as: uid)
            return t
        }
        return nil
    }

    private func refreshKnown() async {
        guard Date().timeIntervalSince(knownAt) > 60 else { return }
        knownAt = Date()
        known = await MainActor.run {
            let lib = MusicHub.shared.library
            var m: [String: MusicTrack] = [:]
            for t in lib.liked { m[t.uid] = t }
            for r in lib.history.suffix(2_000) { m[r.track.uid] = r.track }
            return m
        }
    }

    private func spendNetwork() -> Bool {
        let now = Date()
        if now.timeIntervalSince(windowStart) > 60 { windowStart = now; windowCount = 0 }
        guard windowCount < Self.networkPerMinute else { return false }
        windowCount += 1
        return true
    }

    private func fetch(uid: String) async -> MusicTrack? {
        guard let colon = uid.firstIndex(of: ":") else { return nil }
        let providerID = String(uid[..<colon]), id = String(uid[uid.index(after: colon)...])
        guard let provider = await MainActor.run(body: { MusicHub.shared.registry.metadataProvider(id: providerID) }) else { return nil }
        guard let t = try? await provider.track(id: id), !t.title.isEmpty else { misses.insert(uid); return nil }
        return t
    }

    private func remember(_ t: MusicTrack, as uid: String) {
        resolved[uid] = t
        resolvedOrder.append(uid)
        if resolvedOrder.count > Self.cacheLimit {
            let drop = resolvedOrder.prefix(resolvedOrder.count - Self.cacheLimit)
            for k in drop { resolved[k] = nil }
            resolvedOrder.removeFirst(drop.count)
        }
        if misses.count > Self.cacheLimit { misses.removeAll() }
    }
}
