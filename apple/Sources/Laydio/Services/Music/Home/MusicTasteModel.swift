import Foundation

/// A small taste model that is trained on the device from the person's own plays and never leaves it.
///
/// Every song is a bag of features (its artists, its language, its decade, its album or film). Each feature has a short learned vector. The vectors are trained with
/// skip-gram and negative sampling over the person's listening sessions (the item2vec idea used by music services): two songs played close together in one
/// session are pulled together, a song that was left after a few seconds is pushed away from the song that came before it. A song the model has never seen is still
/// placed by its features, so a new artist who shares a language, an era or a film with what the person plays is found, which a count of plays cannot do.
///
/// The person's taste is one vector: their plays added up with the newest counting most, a full listen counting more than a part listen, a skip counting against.
/// A session vector is the song now playing and the last few before it, blended with the taste: it is what "what next" asks.
///
/// Pure and deterministic: the same history trains the same model.
struct MusicTasteModel: Sendable {
    static let dim = 24
    static let sessionGap: TimeInterval = 40 * 60
    static let window = 3
    static let negatives = 4
    static let epochs = 4
    static let maxRecords = 3_000
    static let halfLifeDays = 30.0
    /// The least number of learned features before the model is trusted at all.
    static let minFeatures = 8

    private(set) var vectors: [String: [Float]] = [:]
    private(set) var taste: [Float]?

    var isUseful: Bool { taste != nil && vectors.count >= Self.minFeatures }

    // MARK: features

    /// The features a song is placed by, with how much each says. The artist says most, the album or film nearly as much, the language and the decade less.
    static func features(of t: MusicTrack) -> [(name: String, weight: Float)] {
        var out: [(String, Float)] = []
        for ref in t.artists.prefix(3) where MusicCompilationArtist.isUsableArtist(ref) && !ref.name.isEmpty && !ref.isUploaderChannel(of: t) {
            let k = HomeKeys.fold(ref.name)
            if !k.isEmpty { out.append(("a:" + k, 1.0)) }
        }
        if let a = t.album, !a.title.isEmpty {
            let k = HomeKeys.fold(a.title)
            if !k.isEmpty { out.append(("b:" + k, 0.8)) }
        }
        let lang = HomeKeys.bucket(t)
        if !lang.isEmpty { out.append(("l:" + lang, 0.5)) }
        if let d = t.album?.releaseDate, d.count >= 4, let y = Int(d.prefix(4)), y >= 1950 { out.append(("d:\(y / 5 * 5)", 0.45)) }
        return out
    }

    /// The features of something that is not a song (an artist or album card): its artist, and its language.
    static func features(artistKey: String, bucket: String) -> [(name: String, weight: Float)] {
        var out: [(String, Float)] = []
        if !artistKey.isEmpty { out.append(("a:" + artistKey, 1.0)) }
        if !bucket.isEmpty { out.append(("l:" + bucket, 0.5)) }
        return out
    }

    private static func initial(_ feature: String) -> [Float] {
        var rng = HomeRandom.child(of: 0x5EED, feature)
        return (0..<dim).map { _ in Float.random(in: -0.1...0.1, using: &rng) }
    }

    // MARK: vectors

    private static func normalised(_ v: [Float]) -> [Float]? {
        let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard n > 1e-6 else { return nil }
        return v.map { $0 / n }
    }

    private static func dot(_ a: [Float], _ b: [Float]) -> Float {
        var s: Float = 0
        for i in 0..<min(a.count, b.count) { s += a[i] * b[i] }
        return s
    }

    /// The song's place: the weighted mean of the learned vectors of the features the model knows. Nil when it knows none of them.
    func vector(features f: [(name: String, weight: Float)]) -> [Float]? {
        var sum = [Float](repeating: 0, count: Self.dim)
        var any = false
        for (name, w) in f {
            guard let v = vectors[name] else { continue }
            any = true
            for i in 0..<Self.dim { sum[i] += v[i] * w }
        }
        return any ? Self.normalised(sum) : nil
    }

    func vector(of t: MusicTrack) -> [Float]? { vector(features: Self.features(of: t)) }

    // MARK: asking

    /// How close a song is to the person's taste, -1...1, or nil when the model cannot place it.
    func affinity(of t: MusicTrack) -> Double? {
        guard isUseful, let taste, let v = vector(of: t) else { return nil }
        return Double(Self.dot(taste, v))
    }

    func affinity(artistKey: String, bucket: String) -> Double? {
        guard isUseful, let taste, let v = vector(features: Self.features(artistKey: artistKey, bucket: bucket)) else { return nil }
        return Double(Self.dot(taste, v))
    }

    /// A weight multiplier for a draw: a song near the taste is drawn more, a song far from it less, never to zero (the draw stays a draw). 1 when unknown.
    func boost(affinity a: Double?) -> Double {
        guard let a else { return 1 }
        return min(2.2, max(0.55, exp(1.15 * a)))
    }

    func boost(_ t: MusicTrack) -> Double { boost(affinity: affinity(of: t)) }

    func boost(_ item: HomeItem) -> Double {
        if let t = item.track { return boost(t) }
        return boost(affinity: affinity(artistKey: item.artistKey, bucket: item.bucket))
    }

    /// The vector "what next" asks: the song that is playing counts most, the songs just before it less, and the long-term taste a little, so a session
    /// follows its own mood and still sounds like the person.
    func session(playing: MusicTrack, before: [MusicTrack]) -> [Float]? {
        var sum = [Float](repeating: 0, count: Self.dim)
        var any = false
        func add(_ v: [Float]?, _ w: Float) { guard let v else { return }; any = true; for i in 0..<Self.dim { sum[i] += v[i] * w } }
        add(vector(of: playing), 1.0)
        for (n, t) in before.prefix(4).enumerated() { add(vector(of: t), 0.6 / Float(n + 1)) }
        if any, let taste { add(taste, 0.35) }
        return any ? Self.normalised(sum) : nil
    }

    /// How well a candidate follows a session: -1...1, nil when the model cannot place it.
    func fit(_ t: MusicTrack, session: [Float]) -> Double? {
        guard let v = vector(of: t) else { return nil }
        return Double(Self.dot(session, v))
    }

    // MARK: training

    private struct Step { var a: [(Int, Float)]; var b: [(Int, Float)]; var positive: Bool }

    /// Trains from the person's plays (any order) and likes. Skips are the plays `HomeTaste.isSkip` names; a play counts when `HomeTaste.counts` says so.
    static func train(history: [PlayRecord], liked: [MusicTrack], now: Date = Date()) -> MusicTasteModel {
        let records = history.filter { $0.at <= now.addingTimeInterval(3600) && !($0.track.isPodcast ?? false) }
            .sorted { $0.at < $1.at }.suffix(maxRecords)
        var index: [String: Int] = [:]
        var names: [String] = []
        func id(_ f: String) -> Int {
            if let i = index[f] { return i }
            index[f] = names.count; names.append(f); return names.count - 1
        }
        func bag(_ t: MusicTrack) -> [(Int, Float)] { features(of: t).map { (id($0.name), $0.weight) } }

        enum Kind { case heard, skipped, other }
        var seq: [(bag: [(Int, Float)], kind: Kind, at: Date)] = []
        for r in records {
            let kind: Kind = HomeTaste.counts(r) ? .heard : (HomeTaste.isSkip(r, now: now) ? .skipped : .other)
            guard kind != .other else { continue }
            let b = bag(r.track)
            if !b.isEmpty { seq.append((b, kind, r.at)) }
        }
        var steps: [Step] = []
        var heardBags: [[(Int, Float)]] = []
        for (i, s) in seq.enumerated() {
            if s.kind == .heard { heardBags.append(s.bag) }
            guard i > 0 else { continue }
            // look back within the same session
            var j = i - 1
            while j >= 0, i - j <= window, s.at.timeIntervalSince(seq[j].at) <= sessionGap {
                let prev = seq[j]
                if prev.kind == .heard {
                    if s.kind == .heard { steps.append(Step(a: prev.bag, b: s.bag, positive: true)) }
                    else if s.kind == .skipped { steps.append(Step(a: prev.bag, b: s.bag, positive: false)) }
                }
                j -= 1
            }
        }
        // liked songs sit together as one long taste: neighbours in the likes are a weak session
        var likedBags: [[(Int, Float)]] = []
        for t in liked.prefix(600) { let b = bag(t); if !b.isEmpty { likedBags.append(b) } }
        for i in 1..<max(1, likedBags.count) { steps.append(Step(a: likedBags[i - 1], b: likedBags[i], positive: true)) }
        heardBags += likedBags

        guard !names.isEmpty else { return MusicTasteModel() }
        var table = names.map { initial($0) }
        if !steps.isEmpty, heardBags.count > 1 {
            var rng = HomeSeededGenerator(seed: 0xA11CE)
            for epoch in 0..<epochs {
                let lr = Float(0.06 - 0.012 * Double(epoch))
                for st in steps {
                    update(&table, st.a, st.b, positive: st.positive, lr: lr)
                    if st.positive {
                        for _ in 0..<negatives {
                            let n = heardBags[Int(rng.next() % UInt64(heardBags.count))]
                            update(&table, st.a, n, positive: false, lr: lr * 0.5)
                        }
                    }
                }
            }
        }
        var model = MusicTasteModel()
        // only features that took part in a step are learned; the rest stay unplaced rather than noise
        var used = Set<Int>()
        for st in steps { for (i, _) in st.a { used.insert(i) }; for (i, _) in st.b { used.insert(i) } }
        for i in used { if let v = normalised(table[i]) { model.vectors[names[i]] = v } }
        model.taste = model.tasteVector(records: Array(records), liked: liked, now: now)
        return model
    }

    private static func mean(_ table: [[Float]], _ bag: [(Int, Float)]) -> [Float] {
        var m = [Float](repeating: 0, count: dim)
        var total: Float = 0
        for (i, w) in bag { total += w; for k in 0..<dim { m[k] += table[i][k] * w } }
        if total > 0 { for k in 0..<dim { m[k] /= total } }
        return m
    }

    /// One skip-gram step on two bags: the means are pulled together (positive) or pushed apart (negative) through a logistic score.
    private static func update(_ table: inout [[Float]], _ a: [(Int, Float)], _ b: [(Int, Float)], positive: Bool, lr: Float) {
        let ma = mean(table, a), mb = mean(table, b)
        let s = 1 / (1 + Float(exp(Double(-dot(ma, mb) * 4))))
        let g = ((positive ? 1 : 0) - s) * lr
        let ta = a.reduce(0) { $0 + $1.1 }, tb = b.reduce(0) { $0 + $1.1 }
        for (i, w) in a { for k in 0..<dim { table[i][k] += g * mb[k] * w / max(ta, 0.001) } }
        for (i, w) in b { for k in 0..<dim { table[i][k] += g * ma[k] * w / max(tb, 0.001) } }
    }

    private func tasteVector(records: [PlayRecord], liked: [MusicTrack], now: Date) -> [Float]? {
        var sum = [Float](repeating: 0, count: Self.dim)
        var any = false
        func add(_ t: MusicTrack, _ w: Double) {
            guard let v = vector(of: t) else { return }
            any = true
            for i in 0..<Self.dim { sum[i] += v[i] * Float(w) }
        }
        for r in records {
            let age = max(0, now.timeIntervalSince(r.at)) / 86_400
            let decay = pow(0.5, age / Self.halfLifeDays)
            if HomeTaste.counts(r) { add(r.track, decay * HomeTaste.completion(r)) }
            else if HomeTaste.isSkip(r, now: now) { add(r.track, -0.6 * decay) }
        }
        for t in liked.prefix(600) { add(t, 0.5) }
        return any ? Self.normalised(sum) : nil
    }
}

/// The trained model, kept between asks. Training runs off the main thread; a screen or the player reads the latest finished model without waiting.
final class MusicTasteModelStore: @unchecked Sendable {
    static let shared = MusicTasteModelStore()
    private let lock = NSLock()
    private var model = MusicTasteModel()
    private var stamp: Stamp?
    private var training = false

    private struct Stamp: Equatable { var plays: Int; var last: Date?; var liked: Int }

    /// The latest finished model (an empty one before the first training ends).
    func current() -> MusicTasteModel { lock.withLock { model } }

    /// Trains in the background when the history has changed since the last training.
    func refresh(history: [PlayRecord], liked: [MusicTrack]) {
        let s = Stamp(plays: history.count, last: history.map(\.at).max(), liked: liked.count)
        let go = lock.withLock { () -> Bool in
            guard !training, s != stamp else { return false }
            training = true; return true
        }
        guard go else { return }
        Task.detached(priority: .utility) { [self] in
            let m = MusicTasteModel.train(history: history, liked: liked)
            lock.withLock { model = m; stamp = s; training = false }
        }
    }

    /// Trains now when stale and returns the model: for work that already runs off the main thread (composing the page).
    func trained(history: [PlayRecord], liked: [MusicTrack]) -> MusicTasteModel {
        let s = Stamp(plays: history.count, last: history.map(\.at).max(), liked: liked.count)
        if let hit = lock.withLock({ stamp == s ? model : nil }) { return hit }
        let m = MusicTasteModel.train(history: history, liked: liked)
        lock.withLock { model = m; stamp = s }
        return m
    }

    func clear() { lock.withLock { model = MusicTasteModel(); stamp = nil } }
}
