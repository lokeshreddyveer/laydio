import Foundation
import Testing
@testable import Laydio

@Suite("Suggestions: the listener's languages first")
struct UserLanguageOrderTests {
    private struct Item: Equatable { let name: String; let lang: String? }
    private let ranked = ["telugu", "tamil"]

    @Test func mostListenedLanguageComesFirstThenTheNextThenUnknownThenOthers() {
        let items = [Item(name: "hindi", lang: "hi"), Item(name: "none", lang: nil), Item(name: "tamil", lang: "ta"), Item(name: "telugu", lang: "te")]
        let out = MusicUserLanguages.languageFirst(items, ranked: ranked) { $0.lang }
        #expect(out.map(\.name) == ["telugu", "tamil", "none", "hindi"])
    }

    @Test func withinALanguageTheIncomingOrderIsKept() {
        let items = [Item(name: "a", lang: "ta"), Item(name: "b", lang: "telugu"), Item(name: "c", lang: "ta"), Item(name: "d", lang: "te")]
        let out = MusicUserLanguages.languageFirst(items, ranked: ranked) { $0.lang }
        #expect(out.map(\.name) == ["b", "d", "a", "c"])
    }

    @Test func latinScriptIsNotAKnownLanguage() {
        #expect(MusicUserLanguages.rank("latin", in: ranked) == ranked.count)
        #expect(MusicUserLanguages.rank("hi", in: ranked) == ranked.count + 1)
        #expect(MusicUserLanguages.rank(Set(["hi", "te"]), in: ranked) == 0)
    }

    @Test func nothingMovesWithoutEnoughListening() {
        let items = [Item(name: "x", lang: "hi"), Item(name: "y", lang: "te")]
        #expect(MusicUserLanguages.languageFirst(items, ranked: []) { $0.lang } == items)
    }
}

@Suite("Suggestions: session languages lead", .serialized)
struct UserLanguageSessionTests {
    @Test func sessionThenChosenThenHistoryEachOnce() {
        #expect(MusicUserLanguages.merge(session: ["tamil"], explicit: ["hindi", "telugu"], history: ["telugu", "tamil", "kannada"])
                == ["tamil", "hindi", "telugu", "kannada"])
    }

    private static func song(_ title: String) -> MusicTrack { MusicTrack(id: title, providerID: "fixture", title: title, durationMs: 200_000, artists: [MusicArtistRef(id: "a", name: "Fixture")]) }
    private static let telugu = (0..<6).map { song("తెలుగు పాట \($0)") }
    private static let tamil = (0..<4).map { song("தமிழ் பாடல் \($0)") }
    private static let hindi = (0..<4).map { song("हिंदी गाना \($0)") }

    @Test func aStartedTamilAlbumLeadsATeluguListenerWhileItIsListenedTo() {
        MusicUserLanguages.reset()
        defer { MusicUserLanguages.reset() }
        MusicUserLanguages.refresh(from: Self.telugu)
        #expect(MusicUserLanguages.ranked.first == "telugu")
        let start = Date()
        MusicUserLanguages.noteSession(Self.tamil, at: start)                 // explicit: takes effect at once
        #expect(MusicUserLanguages.ranked(at: start).first == "tamil")
        MusicUserLanguages.noteListening(true, at: start)
        // Still playing hours later (a long session, autoplay continuing): the session never runs out while music plays.
        #expect(MusicUserLanguages.ranked(at: start.addingTimeInterval(5 * 60 * 60)).first == "tamil")
        // Paused: it survives a short break, then the long-term taste returns.
        let pause = start.addingTimeInterval(5 * 60 * 60)
        MusicUserLanguages.noteListening(false, at: pause)
        #expect(MusicUserLanguages.ranked(at: pause.addingTimeInterval(MusicUserLanguages.idleGap - 60)).first == "tamil")
        #expect(MusicUserLanguages.ranked(at: pause.addingTimeInterval(MusicUserLanguages.idleGap + 60)).first == "telugu")
    }

    @Test func explicitChangesTakeEffectImmediately() {
        MusicUserLanguages.reset()
        defer { MusicUserLanguages.reset() }
        MusicUserLanguages.refresh(from: Self.telugu)
        let t = Date()
        MusicUserLanguages.noteSession(Self.tamil, at: t)
        MusicUserLanguages.noteListening(true, at: t)
        // A Hindi song picked from the queue leads at once; Tamil stays next.
        MusicUserLanguages.notePicked(Self.hindi[0], at: t.addingTimeInterval(10))
        #expect(Array(MusicUserLanguages.ranked(at: t.addingTimeInterval(11)).prefix(3)) == ["hindi", "tamil", "telugu"])
        // A new album replaces the session at once.
        MusicUserLanguages.noteSession(Self.telugu, at: t.addingTimeInterval(20))
        #expect(MusicUserLanguages.ranked(at: t.addingTimeInterval(21)).first == "telugu")
        #expect(!MusicUserLanguages.ranked(at: t.addingTimeInterval(21)).contains("hindi"))
        // Stop playback ends the session at once.
        MusicUserLanguages.noteSession(Self.tamil, at: t.addingTimeInterval(30))
        MusicUserLanguages.endSession()
        #expect(MusicUserLanguages.ranked(at: t.addingTimeInterval(31)).first == "telugu")
    }

    @Test func withinALanguageComposersComeBeforeSingersBeforeTheRest() {
        #expect(MusicRecCreatorOrder.rank(.verifiedDirect, .versionOf) < MusicRecCreatorOrder.rank(.sameArtist, .sameMusicDirector))
        #expect(MusicRecCreatorOrder.rank(.sameArtist, .sameMusicDirector) < MusicRecCreatorOrder.rank(.sameArtist, .sameSinger))
        #expect(MusicRecCreatorOrder.rank(.sameArtist, .sameComposer) < MusicRecCreatorOrder.rank(.sharedFilm, .sameFilm))
        #expect(MusicRecCreatorOrder.rank(.sameArtist, .sameSinger) < MusicRecCreatorOrder.rank(.genre, .sameGenre))
    }
}
