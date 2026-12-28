import Testing
import Foundation
@testable import Laydio

// Batch 5: durable progress (completion rule, guid aliases, throttled writes, old data), the show's own order, failures, downloads and the feed store.

@MainActor private final class Engine: PodcastAudioEngine {
    var onEnded: (() -> Void)?
    var onFailed: (() -> Void)?
    var position: TimeInterval = 0
    var duration: TimeInterval? = 3600
    var loaded: [(URL, TimeInterval)] = []
    var playing = false
    func load(_ url: URL, start: TimeInterval) { loaded.append((url, start)); position = start }
    func play(rate: Double) { playing = true }
    func pause() { playing = false }
    func setRate(_ rate: Double) {}
    func seek(to t: TimeInterval) { position = t }
    func setVolume(_ v: Double) {}
    func stop() { playing = false }
}

private func defaults() -> UserDefaults { TestDefaults.make("podcast.b5.\(UUID())")! }
private let show = PodcastSubscription(feedURL: URL(string: "https://feeds.example/serial.xml")!, title: "Serial Show", author: "Host", artwork: nil)
private func ep(_ n: Int, url: String? = nil, season: Int? = nil, number: Int? = nil, day: Int? = nil) -> PodcastEpisode {
    PodcastEpisode(id: "guid-\(n)", title: "Episode \(n)", summary: "", audioURL: URL(string: url ?? "https://cdn.example/\(n).mp3")!,
                   published: Date(timeIntervalSince1970: 1_700_000_000 + Double(day ?? n) * 86_400), duration: 3600, number: number, season: season)
}
private func ref(_ e: PodcastEpisode) -> PodcastEpisodeRef { PodcastEpisodeRef(e, show: show) }

@MainActor private func player(_ d: UserDefaults = defaults()) -> (PodcastPlayer, Engine, PodcastLibrary) {
    let lib = PodcastLibrary(defaults: d); let e = Engine()
    return (PodcastPlayer(library: lib, engine: e, autoTick: false), e, lib)
}

@Suite("Podcasts: completion and progress") @MainActor struct PodcastProgressRulesTests {
    @Test func onlyNearlyAllHeardCountsAsFinished() {
        #expect(!PodcastCompletion.isComplete(position: 20, duration: 3600))          // an accidental tap
        #expect(!PodcastCompletion.isComplete(position: 1800, duration: 3600))
        #expect(PodcastCompletion.isComplete(position: 3430, duration: 3600))         // 95 %
        #expect(PodcastCompletion.isComplete(position: 3560, duration: 3600))         // the last 45 seconds of a long one
        #expect(!PodcastCompletion.isComplete(position: 40, duration: 90))            // the tail rule never applies to a short clip
        #expect(!PodcastCompletion.isComplete(position: 100, duration: nil))
    }

    @Test func nextAfterAShortListenKeepsThePlaceAndTheEpisodeUnplayed() {
        let (p, e, lib) = player()
        p.play(ref(ep(1))); e.position = 25
        p.next()
        #expect(!lib.isPlayed(ref(ep(1)).itemID))
        #expect(lib.progress(ref(ep(1)).itemID)?.position == 25)
    }

    @Test func nextAfterTheEndMarksItPlayed() {
        let (p, e, lib) = player()
        p.play(ref(ep(1))); e.position = 3500
        p.next()
        #expect(lib.isPlayed(ref(ep(1)).itemID))
    }

    @Test func playFromBeginningClearsThePlaceAndThePlayedMark() {
        let (p, e, lib) = player()
        lib.setPosition(ref(ep(2)), position: 900, duration: 3600)
        p.play(ref(ep(2)), fromStart: true)
        #expect(e.loaded.last?.1 == 0 && p.position == 0)
        lib.markPlayed(ref(ep(2)), true)
        p.play(ref(ep(2)), fromStart: true)
        #expect(!lib.isPlayed(ref(ep(2)).itemID))
    }

    @Test func progressFollowsTheGuidWhenTheHostMovesTheFile() {
        let d = defaults(); let lib = PodcastLibrary(defaults: d)
        let old = ep(3, url: "https://old-cdn.example/3.mp3")
        lib.setPosition(ref(old), position: 1200, duration: 3600)
        let moved = ep(3, url: "https://new-cdn.example/3.mp3")
        #expect(lib.progress(of: moved)?.position == 1200)                         // read through the guid
        #expect(lib.startPosition(ref(moved)) == 1200)
        lib.setPosition(ref(moved), position: 1300, duration: 3600)                // written under the new address, the old entry moves
        let again = PodcastLibrary(defaults: d)
        #expect(again.progress(ref(moved).itemID)?.position == 1300 && again.progress(ref(old).itemID) == nil)
    }

    @Test func aLibrarySavedBeforeTheNewFieldsStillOpens() throws {
        let d = defaults()
        let r = ref(ep(4))
        let oldJSON = """
        {"progress":{"\(r.itemID)":{"position":321,"played":false,"updated":0}},"recents":[],"queue":[],"shows":{},"prefs":{"speed":1,"skipBack":15,"skipForward":30},"latest":{},"seen":{}}
        """
        d.set(Data(oldJSON.utf8), forKey: "podcasts.library.v1")
        let lib = PodcastLibrary(defaults: d)
        #expect(lib.progress(r.itemID)?.position == 321 && lib.continuesShow)
    }

    @Test func playingWritesThePlaceEveryFifteenSecondsNotEveryTick() {
        let (p, e, lib) = player()
        let r = ref(ep(5))
        p.play(r)
        e.position = 6; p.tick()
        #expect(lib.progress(r.itemID)?.position == 0)                             // not yet written
        e.position = 16; p.tick()
        #expect(lib.progress(r.itemID)?.position == 16)
        e.position = 20; p.flush()
        #expect(lib.progress(r.itemID)?.position == 20)                            // leaving the app writes at once
    }

    @Test func aFailedEpisodeStopsPausedAndTryAgainReloadsIt() {
        let (p, e, _) = player()
        p.play(ref(ep(6))); e.position = 400
        e.onFailed?()
        #expect(p.failed && !p.isPlaying && p.current != nil)
        p.resume()
        #expect(!p.failed && p.isPlaying && e.loaded.count == 2)
    }
}

@Suite("Podcasts: show order and follow-on") @MainActor struct PodcastShowOrderTests {
    private var feed: PodcastFeed {
        var f = PodcastFeed(); f.title = "Serial Show"; f.isSerial = true
        // published out of order on purpose: a serial show is heard by season and number
        f.episodes = [ep(3, season: 1, number: 3, day: 1), ep(1, season: 1, number: 1, day: 3), ep(2, season: 1, number: 2, day: 2), ep(4, season: 2, number: 1, day: 0)]
        return f
    }

    @Test func serialShowsFollowSeasonAndNumber() {
        #expect(PodcastShowOrder.listening(feed).map(\.title) == ["Episode 1", "Episode 2", "Episode 3", "Episode 4"])
    }

    @Test func nextSkipsPlayedEpisodesAndStaysInTheShow() {
        let f = feed
        let next = PodcastShowOrder.neighbour(of: ref(ep(1)), in: f, forward: true) { $0.title == "Episode 2" }
        #expect(next?.title == "Episode 3")
        #expect(PodcastShowOrder.neighbour(of: ref(ep(4, season: 2, number: 1, day: 0)), in: f, forward: true) { _ in false } == nil)
        #expect(PodcastShowOrder.neighbour(of: ref(ep(3)), in: f, forward: false) { _ in false }?.title == "Episode 2")
    }

    @Test func theEndGoesOnWithTheShowOnlyWhenAllowed() {
        let (p, e, lib) = player()
        let f = feed
        p.followOn = { r in PodcastShowOrder.neighbour(of: r, in: f, forward: true) { _ in false }.map { PodcastEpisodeRef($0, show: show) } }
        p.play(ref(ep(1))); e.onEnded?()
        #expect(p.current?.title == "Episode 2" && p.isPlaying)
        lib.continuesShow = false
        e.onEnded?()
        #expect(p.current?.title == "Episode 2" && !p.isPlaying)
    }

    @Test func upNextComesBeforeTheShowsNextEpisode() {
        let (p, e, lib) = player()
        p.followOn = { _ in PodcastEpisodeRef(ep(9), show: show) }
        lib.addToQueue(ref(ep(7)))
        p.play(ref(ep(1))); e.onEnded?()
        #expect(p.current?.title == "Episode 7")
    }

    @Test func newEpisodesAreRecentAndUnplayed() {
        var f = PodcastFeed(); f.title = "x"
        let now = Date(timeIntervalSince1970: 1_700_000_000 + 10 * 86_400)
        f.episodes = (1...10).map { ep($0) }
        let picked = PodcastNewEpisodes.pick(f, show: show, days: 3, perShow: 5, now: now) { $0.title == "Episode 9" }
        #expect(picked.map(\.title) == ["Episode 10", "Episode 8", "Episode 7"])
    }
}

@Suite("Podcasts: feeds") struct PodcastFeedTests {
    static let rss = """
    <?xml version="1.0"?><rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel><title>Telugu Talk</title><language>te-IN</language>
    <itunes:type>serial</itunes:type>
    <item><title>One</title><guid>g1</guid><enclosure url="https://cdn.example/1.mp3"/><itunes:episode>1</itunes:episode><itunes:season>2</itunes:season></item>
    </channel></rss>
    """

    @Test func theFeedsOwnLanguageAndOrderAreRead() throws {
        let f = try #require(PodcastParser.parse(Data(Self.rss.utf8)))
        #expect(f.language == "te-IN" && f.languageCode == "te" && f.isSerial)
        #expect(f.episodes.first?.number == 1 && f.episodes.first?.season == 2)
        #expect(PodcastFeed.baseLanguage("") == nil && PodcastFeed.baseLanguage("en_US") == "en" && PodcastFeed.baseLanguage("12") == nil)
    }

    @Test func aFeedWithoutALanguageHasNone() throws {
        let f = try #require(PodcastParser.parse(Data("<rss><channel><title>T</title></channel></rss>".utf8)))
        #expect(f.language == nil && f.languageCode == nil)
    }

    private final class Calls: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0; private(set) var sent: [(String?, String?)] = []
        func hit(_ etag: String?, _ mod: String?) { lock.lock(); n += 1; sent.append((etag, mod)); lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return n }
        var lastETag: String? { lock.lock(); defer { lock.unlock() }; return sent.last?.0 }
    }
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock(); private var t = Date(timeIntervalSince1970: 1_800_000_000)
        var now: Date { lock.lock(); defer { lock.unlock() }; return t }
        func advance(_ s: TimeInterval) { lock.lock(); t = t.addingTimeInterval(s); lock.unlock() }
    }
    private final class Flag: @unchecked Sendable { private let lock = NSLock(); private var v = false
        var value: Bool { get { lock.lock(); defer { lock.unlock() }; return v } set { lock.lock(); v = newValue; lock.unlock() } } }

    @Test func twoLongAddressesWithTheSameStartKeepSeparateDiskCopies() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("feeds-\(UUID())")
        let clock = Clock()
        let base = "https://feeds.example/" + String(repeating: "show/", count: 30)
        let one = URL(string: base + "a.xml")!, two = URL(string: base + "b.xml")!
        #expect(PodcastFeedStore.fileName(for: one) != PodcastFeedStore.fileName(for: two))
        let rss = Self.rss
        let store = PodcastFeedStore(directory: dir, now: { clock.now }) { _, _, _ in PodcastFeedResponse(data: Data(rss.utf8), status: 200, etag: nil) }
        _ = try await store.feed(one)
        let relaunched = PodcastFeedStore(directory: dir, now: { clock.now }) { _, _, _ in throw URLError(.notConnectedToInternet) }
        let other = await relaunched.cached(two), own = await relaunched.cached(one)
        #expect(other == nil)
        #expect(own?.title == "Telugu Talk")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func storeSharesRequestsKeepsFreshFeedsAndRevalidates() async throws {
        let calls = Calls(), clock = Clock(), offline = Flag()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("feeds-\(UUID())")
        let rss = Self.rss
        let store = PodcastFeedStore(directory: dir, now: { clock.now }) { _, etag, mod in
            calls.hit(etag, mod)
            if offline.value { throw URLError(.notConnectedToInternet) }
            try await Task.sleep(nanoseconds: 50_000_000)
            if etag == "v1" { return PodcastFeedResponse(data: nil, status: 304, etag: "v1") }
            return PodcastFeedResponse(data: Data(rss.utf8), status: 200, etag: "v1")
        }
        let url = URL(string: "https://feeds.example/t.xml")!
        async let a = store.feed(url)
        async let b = store.feed(url)
        let (fa, fb) = try await (a, b)
        #expect(fa.title == "Telugu Talk" && fb.title == "Telugu Talk" && calls.count == 1)     // one request for two callers
        _ = try await store.feed(url)
        #expect(calls.count == 1)                                                               // fresh: memory
        clock.advance(PodcastFeedStore.freshFor + 1)
        let again = try await store.feed(url)
        #expect(calls.count == 2 && calls.lastETag == "v1" && again.title == "Telugu Talk")     // conditional, 304 keeps the copy
        // A new store (a relaunch) with the network gone still opens the show from the disk copy.
        offline.value = true
        let relaunched = PodcastFeedStore(directory: dir, now: { clock.now }) { _, _, _ in throw URLError(.notConnectedToInternet) }
        let fromDisk = try await relaunched.feed(url)
        #expect(fromDisk.title == "Telugu Talk")
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("Podcasts: downloads") @MainActor struct PodcastDownloadTests {
    @Test func aDownloadFinishesIsListedSurvivesARelaunchAndIsRemoved() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID())")
        let fake: @Sendable (URL, @escaping @Sendable (Int64, Int64?) -> Void) async throws -> URL = { url, progress in
            progress(50, 100); progress(100, 100)
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("src-\(UUID()).mp3")
            try Data(repeating: 1, count: 1000).write(to: f)
            return f
        }
        let d = PodcastDownloads(directory: dir, download: fake)
        let r = ref(ep(1))
        d.start(r)
        for _ in 0..<100 where !d.isSaved(r.itemID) { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(d.isSaved(r.itemID) && d.localFile(for: r.itemID) != nil && d.saved.map(\.itemID) == [r.itemID] && d.totalBytes == 1000)
        let again = PodcastDownloads(directory: dir, download: fake)
        #expect(again.isSaved(r.itemID))
        again.remove(r.itemID)
        #expect(!again.isSaved(r.itemID) && again.localFile(for: r.itemID) == nil)
        #expect(PodcastDownloads(directory: dir, download: fake).saved.isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func anOldDownloadFinishingLateDoesNotSettleTheRestartedOne() async throws {
        final class Gates: @unchecked Sendable {
            private let lock = NSLock(); private var calls = 0
            private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]; private var opened = Set<Int>()
            func enter() -> Int { lock.withLock { calls += 1; return calls } }
            func wait(_ n: Int) async {
                await withCheckedContinuation { c in
                    lock.lock()
                    if opened.contains(n) { lock.unlock(); c.resume() } else { waiting[n] = c; lock.unlock() }
                }
            }
            func open(_ n: Int) { lock.lock(); opened.insert(n); let c = waiting.removeValue(forKey: n); lock.unlock(); c?.resume() }
        }
        let gates = Gates()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fetch: @Sendable (URL, @escaping @Sendable (Int64, Int64?) -> Void) async throws -> URL = { _, _ in
            let n = gates.enter()
            await gates.wait(n)
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("src-\(UUID()).mp3")
            try Data(repeating: 1, count: 10).write(to: f)
            return f
        }
        let d = PodcastDownloads(directory: dir, download: fetch)
        let r = ref(ep(7))
        d.start(r)
        try await Task.sleep(nanoseconds: 100_000_000)       // the first run is waiting on its gate
        d.cancel(r.itemID)
        d.start(r)                                            // restarted: a second run
        try await Task.sleep(nanoseconds: 100_000_000)
        gates.open(1)                                         // the cancelled run returns now
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(!d.isSaved(r.itemID), "the old run must not mark the new download done")
        gates.open(2)
        for _ in 0..<100 where !d.isSaved(r.itemID) { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(d.isSaved(r.itemID))
    }

    @Test func anOldRunsLateProgressDoesNotMoveTheRestartedDownload() async throws {
        final class Hold: @unchecked Sendable {
            private let lock = NSLock(); private var calls = 0
            private var reporters: [Int: @Sendable (Int64, Int64?) -> Void] = [:]
            func enter(_ p: @escaping @Sendable (Int64, Int64?) -> Void) -> Int { lock.withLock { calls += 1; reporters[calls] = p; return calls } }
            func report(_ n: Int, _ done: Int64) { let p = lock.withLock { reporters[n] }; p?(done, 100) }
        }
        let hold = Hold()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fetch: @Sendable (URL, @escaping @Sendable (Int64, Int64?) -> Void) async throws -> URL = { _, progress in
            _ = hold.enter(progress)
            try await Task.sleep(nanoseconds: 5_000_000_000)
            throw CancellationError()
        }
        let d = PodcastDownloads(directory: dir, download: fetch)
        let r = ref(ep(9))
        d.start(r)
        try await Task.sleep(nanoseconds: 100_000_000)
        d.cancel(r.itemID)
        d.start(r)
        try await Task.sleep(nanoseconds: 100_000_000)
        hold.report(2, 10)                                    // the new run is at 10 %
        try await Task.sleep(nanoseconds: 100_000_000)
        hold.report(1, 90)                                    // the cancelled run reports late
        try await Task.sleep(nanoseconds: 100_000_000)
        guard case .downloading(let f)? = d.item(r.itemID)?.state else { Issue.record("not downloading"); return }
        #expect(abs(f - 0.10) < 0.001)
        d.cancel(r.itemID)
    }

    @Test func aFailedDownloadSaysSoAndCanBeRetried() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID())")
        let d = PodcastDownloads(directory: dir) { _, _ in throw URLError(.timedOut) }
        let r = ref(ep(2))
        d.start(r)
        for _ in 0..<100 where d.item(r.itemID)?.state != .failed { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(d.item(r.itemID)?.state == .failed && !d.isSaved(r.itemID))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func thePlayerPlaysTheDownloadedCopy() {
        let (p, e, _) = player()
        let local = URL(fileURLWithPath: "/tmp/x.audio")
        p.localFile = { _ in local }
        p.play(ref(ep(1)))
        #expect(e.loaded.last?.0 == local && p.isOffline)
    }
}

@Suite("Podcasts: touch words and lists") struct PodcastTouchWordsTests {
    @Test func timeLineSaysPlayedLeftOrLength() {
        #expect(LaydioEpisodeWords.time(progress: PodcastProgress(position: 0, duration: 3600, played: true, updated: .now), duration: 3600) == "Played")
        #expect(LaydioEpisodeWords.time(progress: PodcastProgress(position: 1800, duration: 3600, played: false, updated: .now), duration: 3600) == "30 min left")
        #expect(LaydioEpisodeWords.time(progress: nil, duration: 3900) == "1 h 5 min")
        #expect(LaydioEpisodeWords.time(progress: nil, duration: nil) == nil)
    }

    @Test func showListFiltersAndOrders() {
        var f = PodcastFeed(); f.title = "x"; f.episodes = [ep(1), ep(2), ep(3)]
        let prog: (PodcastEpisode) -> PodcastProgress? = { e in
            e.title == "Episode 1" ? PodcastProgress(position: 0, duration: 3600, played: true, updated: .now)
                : e.title == "Episode 2" ? PodcastProgress(position: 600, duration: 3600, played: false, updated: .now) : nil
        }
        #expect(LaydioEpisodeSort.visible(f, filter: .all, sort: .newest, query: "", progress: prog, downloaded: { _ in false }).map(\.title) == ["Episode 3", "Episode 2", "Episode 1"])
        #expect(LaydioEpisodeSort.visible(f, filter: .unplayed, sort: .oldest, query: "", progress: prog, downloaded: { _ in false }).map(\.title) == ["Episode 2", "Episode 3"])
        #expect(LaydioEpisodeSort.visible(f, filter: .inProgress, sort: .newest, query: "", progress: prog, downloaded: { _ in false }).map(\.title) == ["Episode 2"])
        #expect(LaydioEpisodeSort.visible(f, filter: .downloaded, sort: .newest, query: "", progress: prog, downloaded: { $0.title == "Episode 3" }).map(\.title) == ["Episode 3"])
        #expect(LaydioEpisodeSort.visible(f, filter: .all, sort: .newest, query: "episode 1", progress: prog, downloaded: { _ in false }).count == 1)
    }
}

@Suite("Active audio") @MainActor struct ActiveAudioTests {
    @Test func theOwnerDecidesThenWhateverIsStillLoaded() {
        #expect(LaydioActiveAudio.resolve(owner: .podcasts, music: true, podcast: true, live: false) == .podcast)
        #expect(LaydioActiveAudio.resolve(owner: .music, music: true, podcast: true, live: true) == .music)
        #expect(LaydioActiveAudio.resolve(owner: .liveRadio, music: true, podcast: false, live: true) == .live)
        #expect(LaydioActiveAudio.resolve(owner: .podcasts, music: true, podcast: false, live: false) == .music)   // closed podcast: the song still loaded
        #expect(LaydioActiveAudio.resolve(owner: nil, music: false, podcast: false, live: false) == nil)
    }

    @Test func liveRadioTakesTheAudioFromMusicAndPodcasts() {
        let o = AudioOwnership()
        var paused: [MediaSource] = []
        for s in [MediaSource.music, .podcasts, .liveRadio] { o.register(ClosureAudioParticipant(s, isPlaying: { true }, pause: { paused.append(s) })) }
        o.claim(.liveRadio, reason: .livePlay)
        #expect(Set(paused) == [.music, .podcasts] && o.owner == .liveRadio)
        paused = []
        o.claim(.podcasts, reason: .podcastPlay)
        #expect(Set(paused) == [.music, .liveRadio])
    }
}

@Suite("Podcasts: after the last episode") @MainActor struct PodcastEndedTests {
    @Test func theEngineGoesBackToTheStartSoPlayStartsTheEpisode() {
        let (p, e, _) = player()
        p.play(ref(ep(1)))
        e.position = 3590
        p.ended()
        #expect(p.position == 0 && e.position == 0)
    }
}
