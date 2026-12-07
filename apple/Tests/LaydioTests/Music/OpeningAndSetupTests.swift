import Foundation
import Testing
@testable import Laydio

@Suite("Opening and setup")
struct OpeningAndSetupTests {
    @Test func firstLaunchPlaysTheFullOpeningWithHaptics() {
        let s = LaydioOpeningStyle.decide(firstLaunch: true, reduceMotion: false)
        #expect(s == .full && s.playsHaptics && s.length == 2.8)
    }

    @Test func laterColdLaunchesAreBriefAndSilent() {
        let s = LaydioOpeningStyle.decide(firstLaunch: false, reduceMotion: false)
        #expect(s == .brief && !s.playsHaptics && s.length >= 2.5 && s.length <= 3)
    }

    @Test func reduceMotionIsAStillLogoEvenOnTheFirstLaunch() {
        for first in [true, false] {
            let s = LaydioOpeningStyle.decide(firstLaunch: first, reduceMotion: true)
            #expect(s == .still && !s.playsHaptics && s.length < 1)
        }
    }

    @Test func theBeatsFollowTheSequenceAndFitTheLength() {
        let b = LaydioOpeningBeats.self
        #expect(b.awaken < b.rhythm[0] && b.rhythm[0] < b.rhythm[1] && b.rhythm[1] < b.reveal)
        #expect(b.reveal < b.sweepStart && b.sweepEnd <= b.liftStart && b.liftStart < b.total)
    }

    @Test func theOpeningIsRecordedOnceAndOnlyThenIsItNoLongerFirst() {
        let d = UserDefaults(suiteName: "opening-test-" + UUID().uuidString)!
        #expect(LaydioOpeningLaunch.isFirstLaunch(d))
        LaydioOpeningLaunch.markSeen(d)
        #expect(!LaydioOpeningLaunch.isFirstLaunch(d))
    }

    @Test func theSetupHasTheListeningStepBeforeTheExtras() {
        let all = MusicSetupStep.allCases
        #expect(all == [.languages, .genres, .artists, .listening, .extras])
        var f = MusicSetupFlow()
        for _ in 0..<10 { f.next() }
        #expect(f.step == .extras && f.isLast && f.progress == 1)
    }
}

/// Every choice of the Listening step reaches the setting or the player that Settings uses; "Start new queues shuffled" makes the first play begin shuffled.
@MainActor @Suite(.serialized) struct SetupListeningWiringTests {
    private func hub() throws -> (MusicHub, () -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("setup-wiring-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "setup.wiring.\(UUID().uuidString)"
        let h = MusicHub(directory: root, defaults: UserDefaults(suiteName: suite)!)
        h.library.settings.consentDone = true
        h.player.stopAndClear()
        return (h, { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) })
    }

    private func song(_ id: String) -> MusicTrack { MusicTrack(id: id, providerID: "pp", title: "Song " + id, durationMs: 200_000, artists: []) }

    @Test func everyChoiceIsWrittenWhereSettingsReadsIt() throws {
        let (h, done) = try hub(); defer { done() }
        var c = LaydioSetupListeningChoices.current(h)
        c.automix.enabled = true
        c.startShuffled = true; c.keepShuffleOn = true; c.shuffleWholeQueue = false
        c.autoplay = false; c.normalise = false; c.crossfadeSeconds = 4
        if let other = MusicShuffleMode.allCases.first(where: { $0 != h.player.shuffleMode }) { c.shuffleMode = other }
        c.apply(to: h)
        let p = h.library.settings.player
        #expect(p.automix.enabled && p.startShuffled && p.stickyShuffle && !p.shuffleWholeQueue)
        #expect(h.player.shuffleMode == c.shuffleMode)
        #expect(!h.library.settings.endlessPlayback && !h.library.settings.normalizeVolume)
        #expect(h.library.settings.crossfadeSeconds == 4)
    }

    @Test func startShuffledMakesAnOrdinaryPlayBeginShuffled() throws {
        let (h, done) = try hub(); defer { done() }
        h.play(["1", "2", "3", "4", "5", "6"].map(song), at: 0, sourceName: "L", sourceID: "L")
        #expect(!h.player.shuffle, "off by default: an album plays in order")
        h.library.settings.player.startShuffled = true
        h.play(["1", "2", "3", "4", "5", "6"].map(song), at: 0, sourceName: "L", sourceID: "L")
        #expect(h.player.shuffle, "the shuffle button is already on")
    }

    @Test func theNewPreferenceSurvivesSavingAndOldFilesStayOff() throws {
        var p = MusicPlayerPrefs(); p.startShuffled = true
        let back = try JSONDecoder().decode(MusicPlayerPrefs.self, from: JSONEncoder().encode(p))
        #expect(back.startShuffled)
        #expect(!(try JSONDecoder().decode(MusicPlayerPrefs.self, from: Data("{}".utf8))).startShuffled)
    }
}

/// Every theme keeps its text, accent and surfaces readable, and a stored old value still opens Forge.
struct ThemeReadabilityTests {
    private func lum(_ h: UInt32) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(Double((h >> 16) & 255) / 255) + 0.7152 * lin(Double((h >> 8) & 255) / 255) + 0.0722 * lin(Double(h & 255) / 255)
    }
    private func ratio(_ a: UInt32, _ b: UInt32) -> Double { let x = lum(a), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }

    @Test(arguments: LaydioTheme.allCases) func textAndAccentAreReadable(_ t: LaydioTheme) {
        let p = t.palette
        for ground in [p.background, p.surface, p.card, p.elevated] {
            #expect(ratio(p.text, ground) >= 7, "\(t.title) text on \(String(ground, radix: 16))")
            #expect(ratio(p.textSecondary, ground) >= 4.5, "\(t.title) secondary on \(String(ground, radix: 16))")
            #expect(ratio(p.accent, ground) >= 3, "\(t.title) accent on \(String(ground, radix: 16))")
        }
        for c in p.backdrop { #expect(ratio(p.text, c) >= 7, "\(t.title) text on its backdrop") }
    }

    @Test func thereAreManyThemesAndOldValuesOpenObsidian() {
        #expect(LaydioTheme.allCases.count >= 20)
        #expect(LaydioTheme(stored: "ember") == .obsidian && LaydioTheme(stored: nil) == .obsidian && LaydioTheme(stored: "forge") == .forge && LaydioTheme(stored: "dracula") == .dracula)
        #expect(Set(LaydioTheme.allCases.map(\.title)).count == LaydioTheme.allCases.count)
    }
}

@Suite("Search: a title with a language finds that film")
struct TopResultLanguageTests {
    @Test @MainActor func theTeluguAlbumBeatsAnExactTitledSongInAnotherLanguage() {
        var r = MusicSearchModel.Ranked()
        r.tracks = [MusicTrack(id: "t1", providerID: "fake", title: "Pushpa 2", durationMs: 1000, artists: [MusicArtistRef(id: "", name: "Alexander Shangoi Syiem")])]
        r.albums = [MusicAlbum(id: "a0", providerID: "fake", title: "Pushpa"), MusicAlbum(id: "a1", providerID: "fake", title: "Pushpa 2 The Rule - Telugu")]
        let ctx = MusicSearchRankContext.plain("pushpa 2 telugu")
        let out = MusicSearchModel.derive(r, query: "pushpa 2 telugu", context: ctx)
        guard case .album(let a)? = out.top else { Issue.record("top was \(String(describing: out.top))"); return }
        #expect(a.id == "a1")
    }

    @Test @MainActor func aPlainTitleSearchIsUnchanged() {
        var r = MusicSearchModel.Ranked()
        r.tracks = [MusicTrack(id: "t1", providerID: "fake", title: "Pushpa 2", durationMs: 1000, artists: [MusicArtistRef(id: "", name: "X")])]
        r.albums = [MusicAlbum(id: "a1", providerID: "fake", title: "Pushpa 2 The Rule - Telugu")]
        let out = MusicSearchModel.derive(r, query: "pushpa 2", context: MusicSearchRankContext.plain("pushpa 2"))
        if case .album? = out.top { Issue.record("a plain title search must keep its own ranking") }
    }
}

@Suite("SoundCloud key lookup and search wait")
struct SourceAnswerLimitsTests {
    @Test func theKeyScriptIsNotSkippedForBeingLarge() {
        // The script that holds SoundCloud's key was about 2.96 MB in December 2026; a 2 MB limit made every lookup fail ("page did not carry a client key").
        #expect(SoundCloudClientID.maxBundleBytes >= 4_000_000)
    }

    @Test @MainActor func theSearchWaitsLongerThanACatalogueVerifies() {
        #expect(MusicSearchModel.overallCap > .seconds(6 + 2), "catalogue sources verify for up to 6 s after their own search")
    }

    @Test func theKeyIsFoundInLargeText() {
        let filler = String(repeating: "var a=1;", count: 400_000)   // 3.2 MB
        let script = filler + "this.x={client_id:\"" + String(repeating: "a", count: 32) + "\"}"
        #expect(script.utf8.count > 3_000_000)
        #expect(SoundCloudSiteKey.extract(from: script) == String(repeating: "a", count: 32))
    }
}

@Suite("Search: the film's songs name the film")
struct SupportedAlbumTests {
    private func song(_ n: Int, album: String) -> MusicTrack {
        var t = MusicTrack(id: "s\(n)", providerID: "ytm", title: "Song \(n)", durationMs: 1000, artists: [MusicArtistRef(id: "", name: "Anirudh")])
        t.album = MusicAlbumRef(id: "alb-\(album)", title: album)
        return t
    }

    @Test @MainActor func twoSongsOfAFilmBeatAnArtistWithTheSameName() {
        var r = MusicSearchModel.Ranked()
        r.tracks = [song(1, album: "Leo (Original Motion Picture Soundtrack)"), song(2, album: "Leo (Original Motion Picture Soundtrack)"), song(3, album: "Other")]
        r.artists = [MusicArtist(id: "a1", providerID: "ytm", name: "Leo")]
        let out = MusicSearchModel.derive(r, query: "leo", context: MusicSearchRankContext.plain("leo"))
        guard case .album(let a)? = out.top else { Issue.record("top was \(String(describing: out.top))"); return }
        #expect(a.id == "alb-Leo (Original Motion Picture Soundtrack)")
    }

    @Test @MainActor func oneSongIsNotEnoughToPickAnAlbum() {
        var r = MusicSearchModel.Ranked()
        r.tracks = [song(1, album: "Leo (Original Motion Picture Soundtrack)")]
        let out = MusicSearchModel.derive(r, query: "leo", context: MusicSearchRankContext.plain("leo"))
        if case .album? = out.top { Issue.record("one song must not decide the album") }
    }

    @Test func aSubtitleAndATagAreNotPartOfTheName() {
        #expect(MusicSearchScoring.coreTitle("Baahubali: The Beginning (Original Motion Picture Soundtrack)") == "Baahubali")
        #expect(MusicSearchScoring.coreTitle("Jailer") == "Jailer")
    }
}

@Suite("Search: tie-breaks never beat an exact name")
struct AlbumTieBreakTests {
    @Test func anExactNamedAlbumBeatsALongerNameWithMoreTracks() {
        var film = MusicAlbum(id: "a1", providerID: "ytm", title: "Maharshi"); film.totalTracks = 3; film.releaseDate = "2019-05-09"
        var other = MusicAlbum(id: "a2", providerID: "ytm", title: "Maharshi Valmiki Vandana"); other.totalTracks = 12; other.releaseDate = "1990-01-01"
        #expect(MusicSearchScoring.score(album: film, query: "maharshi") > MusicSearchScoring.score(album: other, query: "maharshi"))
    }

    @Test func aSoundtrackBeatsAOneSongUploadOfTheBareName() {
        var upload = MusicAlbum(id: "a1", providerID: "ytm", title: "Baahubali"); upload.totalTracks = 1
        var film = MusicAlbum(id: "a2", providerID: "ytm", title: "Baahubali: The Beginning (Original Motion Picture Soundtrack)"); film.totalTracks = 8; film.releaseDate = "2015-06-01"
        #expect(MusicSearchScoring.score(album: film, query: "baahubali") > MusicSearchScoring.score(album: upload, query: "baahubali"))
    }
}

@Suite("Search: the source's own best match counts")
struct SourceTopAlbumTests {
    @Test @MainActor func anAlbumTheSourcePutFirstBeatsALookalikeUpload() {
        var upload = MusicAlbum(id: "u1", providerID: "audius", title: "Leo"); upload.totalTracks = 1
        var star = MusicAlbum(id: "s1", providerID: "ytm", title: "Leo (Original Motion Picture Soundtrack)"); star.sourceTop = true; star.totalTracks = 10
        var r = MusicSearchModel.Ranked()
        r.albums = [upload, star]
        let out = MusicSearchModel.derive(r, query: "leo", context: MusicSearchRankContext.plain("leo"))
        guard case .album(let a)? = out.top else { Issue.record("top was \(String(describing: out.top))"); return }
        #expect(a.id == "s1")
    }

    @Test @MainActor func aSourceTopThatDoesNotFitTheWordsIsIgnored() {
        var star = MusicAlbum(id: "s1", providerID: "ytm", title: "Greatest Hits Volume 2"); star.sourceTop = true
        var exact = MusicAlbum(id: "e1", providerID: "ytm", title: "Leo"); exact.totalTracks = 9
        var r = MusicSearchModel.Ranked()
        r.albums = [star, exact]
        let out = MusicSearchModel.derive(r, query: "leo", context: MusicSearchRankContext.plain("leo"))
        guard case .album(let a)? = out.top else { Issue.record("top was \(String(describing: out.top))"); return }
        #expect(a.id == "e1", "a best match that does not fit the search words must not be the top result")
    }
}

@Suite("Film composer hint")
struct FilmComposerHintTests {
    @Test func theInfoboxMusicLineGivesPeopleNotMarkup() {
        let page = """
        {{Infobox film
        | name = Example
        | director = [[Ravi Kant|Ravi Kant Perepu]]
        | music = [[Sricharan Pakala]]<ref>cite</ref>
        | cinematography = Someone
        }}
        """
        #expect(MusicFilmComposerHint.parse(infobox: page) == ["Sricharan Pakala"])
        #expect(MusicFilmComposerHint.parse(infobox: page, field: "director") == ["Ravi Kant Perepu"])
    }

    @Test func severalComposersInAListAreSeparateNames() {
        let page = "{{Infobox film\n| music = {{ubl|[[Amit Trivedi]]|Anwar Khan}}\n| editor = X\n}}"
        #expect(MusicFilmComposerHint.parse(infobox: page) == ["Amit Trivedi", "Anwar Khan"])
    }

    @Test func aPageWithoutTheFieldGivesNothing() {
        #expect(MusicFilmComposerHint.parse(infobox: "no infobox here").isEmpty)
    }
}
