import Testing
import Foundation
@testable import Laydio

// Live radio: metadata kept apart and never guessed, the recommendation order, the directory client, and the player's connection rules.

private func station(_ d: [String: Any]) -> LiveStation? { LiveRadioRules.station(d) }
private func base(_ id: String, _ extra: [String: Any] = [:]) -> [String: Any] {
    var d: [String: Any] = ["stationuuid": id, "name": "Station \(id)", "url_resolved": "https://stream.example/\(id)"]
    for (k, v) in extra { d[k] = v }
    return d
}

@Suite("Live radio: metadata") struct LiveRadioMetadataTests {
    @Test func aTeluguStationInTheUSIsStillTelugu() throws {
        let s = try #require(station(base("a", ["language": "telugu", "languagecodes": "te", "countrycode": "us", "country": "The United States Of America", "state": "Texas", "tags": "telugu,film music"])))
        #expect(s.languageCodes == ["te"] && s.countryCode == "US" && s.region == "Texas")
        #expect(s.tags == ["telugu", "film music"])            // tags stay tags; the language comes only from the language fields
    }

    @Test func aStationInIndiaWithNoLanguageIsNotGivenOne() throws {
        let s = try #require(station(base("b", ["countrycode": "IN", "country": "India", "tags": "news"])))
        #expect(s.languageCodes.isEmpty && !s.hasKnownLanguage && s.countryCode == "IN")
        #expect(LiveRadioRules.declaring("hi", [s]).isEmpty && LiveRadioRules.declaring("te", [s]).isEmpty)
    }

    @Test func languageNamesBecomeCodesOnlyWhenNoCodesWereGiven() throws {
        let s = try #require(station(base("c", ["language": "hindi,english"])))
        #expect(s.languageCodes == ["hi", "en"])
        let t = try #require(station(base("d", ["language": "hindi", "languagecodes": "ur"])))
        #expect(t.languageCodes == ["ur"])                     // the station's own codes win
    }

    @Test func unusableEntriesAreDroppedAndDuplicatesKeptOnce() throws {
        #expect(station(["stationuuid": "x", "name": "No stream"]) == nil)
        #expect(station(base("y", ["url_resolved": "ftp://bad", "url": ""])) == nil)
        #expect(station(["stationuuid": "z", "name": "  ", "url_resolved": "https://s.example/z"]) == nil)
        let json = try JSONSerialization.data(withJSONObject: [base("1"), base("1"), base("2", ["url_resolved": "https://stream.example/1"]), base("3", ["codec": "UNKNOWN", "bitrate": 0, "lastcheckok": 1, "hls": 1])])
        let list = LiveRadioRules.stations(json)
        #expect(list.map(\.id) == ["1", "3"])
        #expect(list[1].codec == nil && list[1].bitrate == nil && list[1].lastCheckOK == true && list[1].isHLS)
    }

    @Test func factsShowOnlyWhatIsKnown() throws {
        let s = try #require(station(base("f", ["languagecodes": "te", "countrycode": "IN", "codec": "AAC", "bitrate": 128])))
        let line = LiveRadioRules.facts(s, locale: Locale(identifier: "en_US"))
        #expect(line == "Telugu · India · AAC 128k")
        let bare = try #require(station(base("g")))
        #expect(LiveRadioRules.facts(bare, locale: Locale(identifier: "en_US")).isEmpty)
    }

    @Test func titlesOnAirAreCleaned() {
        #expect(LiveRadioTitle.clean("StreamTitle='Artist - Song';", station: "X FM") == "Artist - Song")
        #expect(LiveRadioTitle.clean("X FM", station: "X FM") == nil)
        #expect(LiveRadioTitle.clean("  ", station: "X") == nil)
        #expect(LiveRadioTitle.clean("http://x.example", station: "X") == nil)
        #expect(LiveRadioTitle.clean("-", station: "X") == nil)
    }
}

@Suite("Live radio: ranking") struct LiveRadioRankingTests {
    private func s(_ id: String, lang: [String] = [], tags: [String] = [], cc: String? = nil, ok: Bool? = true, clicks: Int = 10) -> LiveStation {
        LiveStation(id: id, name: id, stream: URL(string: "https://s.example/\(id)")!, tags: tags, countryCode: cc, languageCodes: lang, lastCheckOK: ok, clicks: clicks)
    }

    @Test func languageComesBeforeFormatRegionAndPopularity() {
        let taste = LiveRadioRules.Taste(languages: ["te", "en"], tags: ["news": 5], regionCode: "IN")
        let list = [s("popularHindi", lang: ["hi"], tags: ["news"], cc: "IN", clicks: 90_000), s("teluguUS", lang: ["te"], cc: "US", clicks: 5),
                    s("englishNews", lang: ["en"], tags: ["news"], clicks: 100), s("unknownIndia", cc: "IN", clicks: 50_000)]
        #expect(LiveRadioRules.ranked(list, taste: taste).map(\.id) == ["teluguUS", "englishNews", "popularHindi", "unknownIndia"])
    }

    @Test func anUnknownLanguageGetsNoLanguageCredit() {
        let taste = LiveRadioRules.Taste(languages: ["hi"])
        #expect(LiveRadioRules.score(s("u", cc: "IN"), taste: taste) < LiveRadioRules.score(s("h", lang: ["hi"], cc: "US"), taste: taste))
    }

    @Test func brokenAndFailingStationsSink() {
        let taste = LiveRadioRules.Taste(languages: ["en"], failing: ["bad"])
        let ok = s("ok", lang: ["en"]), broken = s("broken", lang: ["en"], ok: false), failing = s("bad", lang: ["en"])
        #expect(LiveRadioRules.ranked([broken, failing, ok], taste: taste).first?.id == "ok")
    }
}

@Suite("Live radio: directory") struct LiveRadioDirectoryTests {
    private final class Log: @unchecked Sendable {
        private let lock = NSLock(); private var hosts: [String] = []
        func add(_ h: String) { lock.lock(); hosts.append(h); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return hosts }
    }

    @Test func aDeadMirrorIsSkippedAndAnswersAreShared() async throws {
        let log = Log()
        let body = try JSONSerialization.data(withJSONObject: [base("1", ["languagecodes": "te"])])
        let dir = LiveRadioDirectory(fetch: { url in
            log.add(url.host ?? "")
            if url.host == LiveRadioDirectory.mirrors[0] { throw URLError(.cannotConnectToHost) }
            try await Task.sleep(nanoseconds: 30_000_000)
            return body
        })
        async let a = dir.stations(.language("telugu"))
        async let b = dir.stations(.language("telugu"))
        let (la, lb) = try await (a, b)
        #expect(la.map(\.id) == ["1"] && lb.map(\.id) == ["1"])
        #expect(log.all == [LiveRadioDirectory.mirrors[0], LiveRadioDirectory.mirrors[1]])      // one failover, one shared request
        _ = try await dir.stations(.language("telugu"))
        #expect(log.all.count == 2)                                                              // cached
        _ = try await dir.stations(.popular)
        #expect(log.all.last == LiveRadioDirectory.mirrors[1])                                   // the mirror that answered is tried first
    }

    @Test func allMirrorsDownIsAnError() async {
        let dir = LiveRadioDirectory(fetch: { _ in throw URLError(.notConnectedToInternet) })
        await #expect(throws: LiveRadioError.self) { try await dir.stations(.popular) }
    }

    @Test @MainActor func queriesAskOnlyForWhatIsNeeded() {
        let (path, items) = LiveRadioQuery.country("IN").path
        #expect(path == "/json/stations/search")
        #expect(items.contains(URLQueryItem(name: "countrycode", value: "IN")) && items.contains(URLQueryItem(name: "hidebroken", value: "true")))
        #expect(LiveRadioHub.directoryName("te") == "telugu")
    }
}

@MainActor private final class FakeLiveEngine: LiveRadioEngine {
    var onEvent: ((LiveRadioEngineEvent) -> Void)?
    var loads = 0, plays = 0, stops = 0
    func load(_ url: URL) { loads += 1 }
    func play() { plays += 1 }
    func stop() { stops += 1 }
    func setVolume(_ v: Float) {}
}

@Suite("Live radio: player") @MainActor struct LiveRadioPlayerTests {
    private func make(instant: Bool) -> (LiveRadioPlayer, FakeLiveEngine, LiveRadioLibrary) {
        let lib = LiveRadioLibrary(defaults: UserDefaults(suiteName: "live.\(UUID())")!)
        let e = FakeLiveEngine()
        let p = LiveRadioPlayer(library: lib, engine: e)
        p.claimAudio = {}; p.releaseAudio = {}; p.countClick = { _ in }
        p.sleepFor = instant ? { @Sendable _ in } : { @Sendable _ in try await Task.sleep(nanoseconds: 3_600_000_000_000) }
        return (p, e, lib)
    }
    private let st = LiveStation(id: "s1", name: "Akashvani", stream: URL(string: "https://s.example/1")!, tags: ["news"], languageCodes: ["te"])

    private func settle() async { for _ in 0..<200 { await Task.yield() } }

    @Test func connectingThenLiveWithTheTitleKeptApart() {
        let (p, e, lib) = make(instant: false)
        p.play(st)
        #expect(p.state == .connecting && e.loads == 1 && lib.recents.first?.id == "s1")
        e.onEvent?(.playing)
        #expect(p.state == .playing && p.isPlaying)
        e.onEvent?(.title("StreamTitle='Singer - Song';"))
        #expect(p.nowTitle == "Singer - Song" && p.station?.name == "Akashvani")
        e.onEvent?(.title("Akashvani"))
        #expect(p.nowTitle == nil)
    }

    @Test func aStationThatNeverPlaysEndsUnavailableAfterBoundedRetries() async {
        let (p, e, _) = make(instant: true)
        p.play(st)
        e.onEvent?(.failed)
        await settle()
        #expect(p.state == .unavailable)
        #expect(e.loads == 1 + LiveRadioPlayer.retryDelays.count)          // never more than the limit
        #expect(p.station?.id == "s1")                                      // no silent switch to another station
    }

    @Test func aManualStopIsNeverFollowedByAReconnect() async {
        let (p, e, _) = make(instant: true)
        p.play(st); e.onEvent?(.playing)
        p.stop()
        e.onEvent?(.failed)
        await settle()
        #expect(p.state == .stopped && e.loads == 1)
    }

    @Test func aDropReconnectsAndRecovers() async {
        let (p, e, _) = make(instant: false)
        p.play(st); e.onEvent?(.playing)
        e.onEvent?(.ended)
        #expect(p.state == .reconnecting(1))
        p.play(st); e.onEvent?(.playing)
        #expect(p.state == .playing)
    }

    @Test func anotherSourceStopsLiveRadio() {
        let (p, e, _) = make(instant: false)
        p.play(st); e.onEvent?(.playing)
        p.yield()
        #expect(p.state == .stopped && !p.isPlaying)
    }

    @Test func closingClearsTheStation() {
        let (p, e, _) = make(instant: false)
        var released = false
        p.releaseAudio = { released = true }
        p.play(st); e.onEvent?(.playing)
        p.close()
        #expect(p.station == nil && p.state == .idle && released)
    }

    @Test func aListenCountsAfterThirtySecondsOnly() async {
        let (p, e, lib) = make(instant: true)
        p.play(st); e.onEvent?(.playing)
        await settle()
        #expect(lib.plays("s1") == 1)
        #expect(lib.taste(region: nil).tags["news"] == 1)
    }
}

@Suite("Live radio: library") @MainActor struct LiveRadioLibraryTests {
    private let st = LiveStation(id: "s1", name: "One", stream: URL(string: "https://s.example/1")!, tags: ["jazz"], languageCodes: ["en"])

    @Test func favouritesAndRecentsPersist() {
        let d = UserDefaults(suiteName: "live.lib.\(UUID())")!
        let lib = LiveRadioLibrary(defaults: d)
        lib.toggleFavourite(st); lib.recordStart(st)
        let again = LiveRadioLibrary(defaults: d)
        #expect(again.isFavourite("s1") && again.recents.map(\.id) == ["s1"])
        again.toggleFavourite(st)
        #expect(!LiveRadioLibrary(defaults: d).isFavourite("s1"))
    }

    @Test func recentsAreBounded() {
        let lib = LiveRadioLibrary(defaults: UserDefaults(suiteName: "live.lib.\(UUID())")!)
        for i in 0..<40 { lib.recordStart(LiveStation(id: "\(i)", name: "\(i)", stream: URL(string: "https://s.example/\(i)")!)) }
        #expect(lib.recents.count == LiveRadioLibrary.recentLimit && lib.recents.first?.id == "39")
    }

    @Test func chosenLanguagesWinAndUnknownTeachesNothing() {
        let lib = LiveRadioLibrary(defaults: UserDefaults(suiteName: "live.lib.\(UUID())")!)
        lib.recordListen(LiveStation(id: "u", name: "u", stream: URL(string: "https://s.example/u")!))
        #expect(!lib.languages.contains(""))
        lib.chosenLanguages = ["te"]
        #expect(lib.languages == ["te"])
    }
}
