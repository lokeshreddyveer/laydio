import Testing
import Foundation
@testable import Laydio

// Batch 6 search: reading the words (language, decade, role, people), language- and role-aware ordering that never removes a result, versions kept
// apart, matching across scripts, and the touch page's pure rules.

private func track(_ title: String, artist: String = "Someone", id: String? = nil, language: String? = nil, year: Int? = nil, film: String? = nil,
                   credits: [MusicCredit] = [], isrc: String? = nil, ms: Int64 = 240_000) -> MusicTrack {
    var t = MusicTrack(id: id ?? title, providerID: "p", title: title, durationMs: ms, artists: [MusicArtistRef(id: artist, name: artist)])
    t.isrc = isrc
    if language != nil || year != nil || film != nil { t.hints = MusicProviderHints(film: film, year: year, language: language) }
    if !credits.isEmpty { t.credits = credits }
    return t
}

@Suite("Search intent: reading the words") struct SearchIntentParseTests {
    @Test func composerLanguageAndNoun() {
        let i = MusicSearchIntent.parse("Devi Sri Prasad Telugu songs")
        #expect(i.language == .telugu && i.core == "devi sri prasad" && i.isNatural)
        #expect(i.ask == "devi sri prasad")
    }

    @Test func decadeAndLanguage() {
        let i = MusicSearchIntent.parse("A. R. Rahman 1990s Tamil songs")
        #expect(i.language == .tamil && i.years == 1990...1999)
        #expect(i.core.contains("rahman"))
    }

    @Test func twoPeopleTogether() {
        let i = MusicSearchIntent.parse("Sid Sriram and Anirudh songs")
        #expect(i.people == ["sid sriram", "anirudh"])
    }

    @Test func moodDecadeLanguageWithNoName() {
        let i = MusicSearchIntent.parse("2000s Telugu melodies")
        #expect(i.years == 2000...2009 && i.language == .telugu && i.mood == "melodies" && i.core.isEmpty)
        #expect(i.ask.lowercased().contains("telugu") && i.ask.contains("melodies"))
    }

    @Test func nativeScriptLanguageName() {
        #expect(MusicSearchIntent.parse("తెలుగు పాటలు").language == .telugu || MusicLanguage.telugu.nativeName == nil)
    }

    @Test func plainTitlesStayAsTyped() {
        for words in ["Love Songs", "Top Gun", "Melody", "Hello"] {
            let i = MusicSearchIntent.parse(words)
            #expect(!i.isNatural || i.mood != nil, "\(words)")
            #expect(i.ask == words || i.isNatural, "\(words)")
        }
        #expect(MusicSearchIntent.parse("Melody").ask == "Melody")
    }

    @Test func rolePhrases() {
        #expect(MusicSearchIntent.parse("music director Ilaiyaraaja").roles == [.composer])
        #expect(MusicSearchIntent.parse("lyrics by Sirivennela").roles == [.lyricist])
        #expect(MusicSearchIntent.parse("singer Chitra").roles == [.singer])
    }

    @Test func yearsAndDecades() {
        #expect(MusicSearchIntent.years("90s") == 1990...1999)
        #expect(MusicSearchIntent.years("2010s") == 2010...2019)
        #expect(MusicSearchIntent.years("1995") == 1995...1995)
        #expect(MusicSearchIntent.years("95s") == nil && MusicSearchIntent.years("12345") == nil)
    }

    @Test func twoLetterWordsAreNotLanguages() {
        #expect(MusicSearchIntent.language(named: "hi") == nil && MusicSearchIntent.language(named: "te") == nil)
        #expect(MusicSearchIntent.language(named: "latin") == nil)
        #expect(MusicSearchIntent.language(named: "hindi") == .hindi)
    }
}

@Suite("Search ranking: language, roles, exact matches") struct SearchRankContextTests {
    @Test func statedLanguageFirstUnknownKeptNeverRemoved() {
        let ctx = MusicSearchRankContext.plain("Devi Sri Prasad Telugu songs")
        let te = track("Song A", artist: "Devi Sri Prasad", id: "a", language: "telugu")
        let unknown = track("Song B", artist: "Devi Sri Prasad", id: "b")
        let ta = track("Song C", artist: "Devi Sri Prasad", id: "c", language: "tamil")
        let out = MusicSearchRanker.mergeTracks([[ta, unknown, te]], query: ctx.intent.raw, context: ctx)
        #expect(out.map(\.id) == ["a", "b", "c"])
        #expect(out.count == 3)                                   // nothing filtered
    }

    @Test func languageIsNeverTakenFromTheSingerOrALatinTitle() {
        let t = track("Nuvvostanante Nenoddantana", artist: "Devi Sri Prasad")
        #expect(MusicSearchRankContext.languageFit(t, asked: .telugu) == .unknown)
        let script = track("నువ్వొస్తానంటే")
        #expect(MusicSearchRankContext.languageFit(script, asked: .telugu) == .script)
    }

    @Test func exactTitleBeatsLanguageAndPopularity() {
        let ctx = MusicSearchRankContext.plain("Kannaana Kanne")
        var popular = track("Kannaana Kanne Remix Jukebox", id: "p", language: "tamil")
        popular.popularity = 10_000_000
        let exact = track("Kannaana Kanne", id: "e")
        let out = MusicSearchRanker.mergeTracks([[popular, exact]], query: ctx.intent.raw, context: ctx)
        #expect(out.first?.id == "e")
    }

    @Test func composerRoleAndBothPeople() {
        let ctx = MusicSearchRankContext.plain("Sid Sriram and Anirudh songs")
        let both = track("X", artist: "Sid Sriram", id: "both", credits: [MusicCredit(name: "Anirudh", role: .music)])
        let one = track("Y", artist: "Sid Sriram", id: "one")
        #expect(ctx.bonus(both) > ctx.bonus(one))
    }

    @Test func decadeNudgesOnlyKnownYears() {
        let ctx = MusicSearchRankContext.plain("2000s Telugu melodies")
        #expect(ctx.bonus(track("a", year: 2004)) > ctx.bonus(track("b")))
        #expect(ctx.bonus(track("c")) > ctx.bonus(track("d", year: 1985)))
    }

    @Test func sessionLanguageIsSoftAndNeverNegative() {
        var ctx = MusicSearchRankContext.plain("Hello")
        ctx.sessionLanguages = [.telugu]
        #expect(ctx.bonus(track("Hello", id: "x", language: "english")) >= 0)
        #expect(ctx.bonus(track("Other", language: "telugu")) == MusicSearchRankContext.sessionLanguage)
    }
}

@Suite("Search: versions stay apart") struct SearchVersionTests {
    @Test func versionsAreDistinct() {
        let original = track("Roja", artist: "A. R. Rahman", id: "1")
        for v in ["Roja (Live)", "Roja - Remix", "Roja (Instrumental)", "Roja (Karaoke)", "Roja (Remastered)"] {
            #expect(!MusicTrackVersion.sameRecording(original, track(v, artist: "A. R. Rahman", id: v)), "\(v)")
        }
    }

    @Test func otherLanguageOrSoundtrackIsAnotherRecording() {
        let a = track("Song", id: "a", language: "tamil", film: "Roja")
        let b = track("Song", id: "b", language: "hindi", film: "Roja")
        let c = track("Song", id: "c", language: "tamil", film: "Other film")
        #expect(!MusicTrackVersion.sameRecording(a, b) && !MusicTrackVersion.sameRecording(a, c))
    }

    @Test func sameISRCMergesDifferentISRCDoesNot() {
        #expect(MusicTrackVersion.sameRecording(track("A", id: "1", isrc: "INX1"), track("A (Official Audio)", id: "2", isrc: "inx1")))
        #expect(!MusicTrackVersion.sameRecording(track("A", id: "1", isrc: "INX1"), track("A", id: "2", isrc: "INX2")))
    }

    @Test func titleAloneNeverMerges() {
        #expect(!MusicTrackVersion.sameRecording(track("Yesterday", artist: "Band A", id: "1"), track("Yesterday", artist: "Band B", id: "2")))
    }
}

@Suite("Search: local matching across scripts") struct SearchLocalMatchTests {
    @Test func romanisedSpellingsMeet() {
        let pool = [track("Awaara Hoon", id: "1"), track("Something else", id: "2")]
        #expect(MusicSearchLocalMatch.tracks(pool, key: .init("avara")).map(\.id) == ["1"])
    }

    @Test func diacriticsAndCaseFold() {
        let pool = [track("Café Del Mar", id: "1")]
        #expect(MusicSearchLocalMatch.tracks(pool, key: .init("cafe del")).count == 1)
    }

    @Test func artistWordsFindTheirSongs() {
        let pool = [track("Song", artist: "Shreya Ghoshal", id: "1")]
        #expect(MusicSearchLocalMatch.tracks(pool, key: .init("shreya")).count == 1)
    }

    @Test func localHitsReadLikesDownloadsAndPlaylists() {
        let hits = MusicSearchModel.localHits("awara", liked: [track("Awaara", id: "1")], playlists: [], downloaded: [track("Awara Hoon", id: "2")], artists: [], albums: [])
        #expect(Set(hits.tracks.map(\.id)) == ["1", "2"])
    }
}

@Suite("Search touch page rules") struct SearchTouchRuleTests {
    @Test func onlyCategoriesWithResults() {
        #expect(LaydioSearchFilter.available([.songs: 3, .radio: 0, .episodes: 2]) == [.all, .songs, .episodes])
        #expect(LaydioSearchFilter.available([:]) == [.all])
    }

    @Test func frequentArtistsFromThisDeviceOnly() {
        let followed = [MusicArtist(id: "1", providerID: "p", name: "Anirudh Ravichander"), MusicArtist(id: "2", providerID: "p", name: "Nobody Searched")]
        let out = LaydioSearchLanding.frequentArtists(recents: ["anirudh ravichander hits"], viewed: [], followed: followed)
        #expect(out.map(\.id) == ["1"])
    }

    @Test func startersNeverInventALanguage() {
        #expect(LaydioSearchLanding.starters(languages: []) == ["1990s", "2000s", "2010s"])
        #expect(LaydioSearchLanding.starters(languages: [.telugu]).allSatisfy { $0.localizedCaseInsensitiveContains("Telugu") })
    }
}

@Suite("Search: the local index") struct SearchLocalIndexTests {
    @Test func theIndexGivesTheSameAnswerAsWorkingItOutEachTime() {
        let pool = (0..<300).map { track("Song \($0) \($0 % 7 == 0 ? "Awaara" : "Other")", artist: "Singer \($0 % 11)", id: "t\($0)") }
        let index = MusicSearchLocalIndex()
        for words in ["awara", "song 12", "singer 3", "other", "zzz", "so"] {
            let key = MusicSearchLocalMatch.Key(words)
            #expect(MusicSearchLocalMatch.tracks(pool, key: key, index: index).map(\.id) == MusicSearchLocalMatch.tracks(pool, key: key).map(\.id), "\(words)")
        }
        #expect(index.count == 300)
    }

    @Test func anEditedSongIsMatchedOnItsNewWordsAndARemovedOneIsDropped() {
        let index = MusicSearchLocalIndex()
        var pool = [track("Old Name", id: "1"), track("Another", id: "2")]
        #expect(MusicSearchLocalMatch.tracks(pool, key: .init("old name"), index: index).map(\.id) == ["1"])
        pool[0].title = "New Name"
        #expect(MusicSearchLocalMatch.tracks(pool, key: .init("old name"), index: index).isEmpty)
        #expect(MusicSearchLocalMatch.tracks(pool, key: .init("new name"), index: index).map(\.id) == ["1"])
        pool.removeLast()
        _ = MusicSearchLocalMatch.tracks(pool, key: .init("x"), index: index)
        #expect(index.count == 1)
    }
}
