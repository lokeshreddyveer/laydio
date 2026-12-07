import Foundation
import Testing
@testable import Laydio

// Autoplay's session rules: the language of what the person chose now outranks long-term taste and shared credits; composers come before singers;
// repeated early skips of one reason push it back without silencing autoplay. Also the queue's section mapping and the cover palette's contrast.

private func song(_ n: Int, _ title: String, artist: String = "A", language: String? = nil) -> MusicTrack {
    var t = MusicTrack(id: "s\(n)", providerID: "p", title: title, durationMs: 200_000, artists: [MusicArtistRef(id: "ar-\(artist)", name: artist)])
    if let language { t.hints = MusicProviderHints(language: language) }
    return t
}

private func src(_ list: @escaping @Sendable (MusicAutoplayRequest) -> [MusicAutoplayCandidate]) -> MusicClosureAutoplaySource {
    MusicClosureAutoplaySource(name: "f", worksOffline: true) { list($0) }
}

private func request(_ seed: MusicTrack, context: [MusicTrack] = [], want: Int = 6) -> MusicAutoplayRequest {
    var r = MusicAutoplayRequest(seed: seed); r.want = want; r.randomSeed = 7; r.contextTracks = context; return r
}

@Suite("Autoplay session language") struct AutoplaySessionLanguageTests {
    @Test func sessionLanguagesNeedAShareAndIgnoreLatin() {
        #expect(MusicAutoplayLanguagePolicy.sessionLanguages([.telugu, .telugu, .telugu, .telugu, .tamil]) == [.telugu, .tamil])
        #expect(MusicAutoplayLanguagePolicy.sessionLanguages(Array(repeating: .telugu, count: 9) + [.tamil]) == [.telugu])
        #expect(MusicAutoplayLanguagePolicy.sessionLanguages([.latin, .latin]).isEmpty)
        #expect(MusicAutoplayLanguagePolicy.sessionLanguages([]).isEmpty)
    }

    /// A Telugu soundtrack with Latin-letter titles: the same composer's Tamil and Hindi songs are rejected because their language is known, even
    /// though the composer link is strong.
    @Test func sameComposerInAnotherLanguageIsNotPlayed() async {
        let seed = song(1, "Ringa Ringa", language: "telugu")
        let teluguDSP = (10..<14).map { song($0, "Telugu tune \($0)", artist: "dsp", language: "te") }
        let tamilDSP = (20..<24).map { song($0, "Tamil tune \($0)", artist: "dsp", language: "ta") }
        let hindiDSP = (30..<34).map { song($0, "Hindi tune \($0)", artist: "dsp", language: "hindi") }
        let pool = (tamilDSP + hindiDSP + teluguDSP).enumerated().map {
            MusicAutoplayCandidate(track: $1, reason: MusicAutoplayReason(.composer, "Devi Sri Prasad"), rank: $0)
        }
        let engine = MusicAutoplayEngine(sources: [src { _ in pool }])
        let picks = await engine.fetch(request(seed, want: 8), context: MusicAutoplayContext())
        #expect(!picks.isEmpty)
        #expect(picks.allSatisfy { MusicLanguageDetector.stated($0.track) == .telugu })
    }

    /// Long-term taste is Telugu, but the person started a Spanish playlist: Spanish continues, Telugu does not.
    @Test func sessionBeatsLongTermTaste() async {
        let spanish = (1..<5).map { song($0, "Canción \($0)", artist: "es\($0)", language: "es") }
        let moreSpanish = (10..<16).map { song($0, "Ritmo \($0)", artist: "e\($0)", language: "spanish") }
        let telugu = (20..<26).map { song($0, "తెలుగు పాట \($0)", artist: "t\($0)") }
        let pool = (telugu + moreSpanish).enumerated().map { MusicAutoplayCandidate(track: $1, reason: MusicAutoplayReason(.radio, "x"), rank: $0) }
        var ctx = MusicAutoplayContext()
        ctx.profile = MusicLanguageProfile.build(from: telugu + telugu)
        ctx.preferredLanguages = [.telugu]
        let engine = MusicAutoplayEngine(sources: [src { _ in pool }])
        let picks = await engine.fetch(request(spanish[0], context: spanish), context: ctx)
        #expect(picks.count == 6)
        #expect(picks.allSatisfy { MusicLanguageDetector.stated($0.track) == .spanish })
    }

    /// A playlist that really mixes Telugu and Hindi keeps both; Tamil stays out.
    @Test func multilingualPlaylistKeepsItsMix() async {
        let chosen = [song(1, "a", language: "te"), song(2, "b", language: "hi"), song(3, "c", language: "te"), song(4, "d", language: "hi")]
        let pool = [song(10, "x", artist: "1", language: "te"), song(11, "y", artist: "2", language: "hi"), song(12, "z", artist: "3", language: "ta"),
                    song(13, "w", artist: "4", language: "te"), song(14, "v", artist: "5", language: "hi")]
            .enumerated().map { MusicAutoplayCandidate(track: $1, reason: MusicAutoplayReason(.radio, "x"), rank: $0) }
        let engine = MusicAutoplayEngine(sources: [src { _ in pool }])
        let picks = await engine.fetch(request(chosen[0], context: chosen, want: 5), context: MusicAutoplayContext())
        #expect(Set(picks.compactMap { MusicLanguageDetector.stated($0.track) }) == [.telugu, .hindi])
    }

    /// The graph's language counts as evidence for the session, so Latin-titled songs still get a session language.
    @Test func graphLanguageNamesTheSession() async {
        let seed = song(1, "Oo Antava")
        let te = (10..<14).map { song($0, "Song \($0)", artist: "a\($0)") }
        let ta = (20..<24).map { song($0, "Paatu \($0)", artist: "b\($0)") }
        let pool = (ta.map { MusicAutoplayCandidate(track: $0, reason: MusicAutoplayReason(.singer, "x"), language: .tamil) }
                    + te.map { MusicAutoplayCandidate(track: $0, reason: MusicAutoplayReason(.singer, "x"), rank: 10, language: .telugu) })
        let engine = MusicAutoplayEngine(sources: [src { _ in pool }], languageOf: { t in t.uid == seed.uid ? .telugu : nil })
        let picks = await engine.fetch(request(seed, want: 4), context: MusicAutoplayContext())
        #expect(picks.count == 4)
        #expect(picks.allSatisfy { te.map(\.uid).contains($0.track.uid) })
    }

    /// Unknown-language songs wait behind songs that fit, but autoplay never goes quiet when they are all there is.
    @Test func unknownLanguageWaitsButNeverSilences() async {
        let seed = song(1, "x", language: "te")
        let unknown = (10..<16).map { song($0, "Plain \($0)", artist: "u\($0)") }
        let fits = (20..<22).map { song($0, "Fit \($0)", artist: "f\($0)", language: "te") }
        let pool = (unknown + fits).enumerated().map { MusicAutoplayCandidate(track: $1, reason: MusicAutoplayReason(.radio, "x"), rank: $0) }
        let engine = MusicAutoplayEngine(sources: [src { _ in pool }])
        let picks = await engine.fetch(request(seed, want: 6), context: MusicAutoplayContext())
        #expect(picks.count == 6)
        #expect(Set(picks.prefix(2).map(\.track.uid)) == Set(fits.map(\.uid)))
    }

    @Test func composerOutranksSinger() {
        #expect(MusicAutoplayReason(.composer).priority < MusicAutoplayReason(.film).priority)
        #expect(MusicAutoplayReason(.musicDirector).priority < MusicAutoplayReason(.singer).priority)
        #expect(MusicAutoplayReason(.singer).priority < MusicAutoplayReason(.genre).priority)
        #expect(MusicAutoplayReason(.genre).priority < MusicAutoplayReason(.affinity).priority)
        #expect(MusicAutoplayReason(.affinity).priority < MusicAutoplayReason(.radio).priority)
    }

    /// Two early skips of "Same singer: X" push X's songs back; one skip does not.
    @Test func repeatedSkipsPushAReasonBack() async {
        let seed = song(1, "s", language: "te")
        let singer = (10..<13).map { MusicAutoplayCandidate(track: song($0, "a\($0)", artist: "x\($0)", language: "te"), reason: MusicAutoplayReason(.singer, "X"), rank: $0) }
        let other = (20..<23).map { MusicAutoplayCandidate(track: song($0, "b\($0)", artist: "y\($0)", language: "te"), reason: MusicAutoplayReason(.genre, "Y"), rank: $0) }
        let engine = MusicAutoplayEngine(sources: [src { _ in singer + other }])
        var ctx = MusicAutoplayContext()
        ctx.skippedReasons = [MusicAutoplayReason(.singer, "X").skipKey: 1]
        let once = await engine.fetch(request(seed, want: 6), context: ctx)
        ctx.skippedReasons = [MusicAutoplayReason(.singer, "X").skipKey: 2]
        let twice = await engine.fetch(request(seed, want: 6), context: ctx)
        #expect(once.count == 6 && twice.count == 6)
        let pushed = Set(singer.map(\.track.uid))
        #expect(twice.prefix(3).allSatisfy { !pushed.contains($0.track.uid) })
        #expect(once.prefix(3).contains { pushed.contains($0.track.uid) })
    }
}

@Suite("Touch queue sections") struct TouchQueueLayoutTests {
    private func rows(_ autos: [Bool]) -> [MusicQueue.Entry] {
        autos.enumerated().map { MusicQueue.Entry(track: song($0, "t\($0)"), auto: $1) }
    }

    @Test func splitsHistoryUpNextAndAutoplay() {
        let l = LaydioQueueLayout(rows: rows([false, false, false, false, true, true]), current: 1)
        #expect(l.history == [0] && l.upNext == [2, 3] && l.autoplay == [4, 5])
        #expect(LaydioQueueLayout(rows: rows([false, false]), current: nil).upNext == [0, 1])
    }

    @Test func moveOffsetsMapToPlayerIndices() {
        let section = [5, 6, 7, 8]
        #expect(LaydioQueueLayout.target(section: section, from: 0, toOffset: 3)! == (5, 7))   // down: the offset is past the row
        #expect(LaydioQueueLayout.target(section: section, from: 3, toOffset: 0)! == (8, 5))   // up
        #expect(LaydioQueueLayout.target(section: section, from: 1, toOffset: 2) == nil)       // no change
        #expect(LaydioQueueLayout.target(section: section, from: 9, toOffset: 0) == nil)
    }
}

@Suite("Cover palette") struct ArtworkPaletteTests {
    typealias RGB = MusicArtworkPalette.RGB

    @Test func colourfulCoverKeepsTextReadable() {
        let reds = Array(repeating: RGB(r: 0.9, g: 0.1, b: 0.1), count: 120)
        let blues = Array(repeating: RGB(r: 0.1, g: 0.2, b: 0.9), count: 60)
        let p = MusicArtworkPalette.make(from: reds + blues + Array(repeating: RGB(r: 0.05, g: 0.05, b: 0.05), count: 76))
        #expect(!p.isMonochrome)
        #expect(p.base.contrast(with: MusicArtworkPalette.white) >= 4.5)
        #expect(p.glow.contrast(with: MusicArtworkPalette.white) >= 4.5)
        #expect(p.accent.contrast(with: p.base) >= 3)
        #expect(p.base.hsv.h < 0.1 || p.base.hsv.h > 0.9)      // the heaviest colour (red) leads
    }

    @Test func greyCoverStaysNeutralAndBrightCoverIsDarkened() {
        let grey = (0..<256).map { i in RGB(r: Double(i) / 255, g: Double(i) / 255, b: Double(i) / 255) }
        #expect(MusicArtworkPalette.make(from: grey) == .neutral)
        let yellow = MusicArtworkPalette.make(from: Array(repeating: RGB(r: 1, g: 0.95, b: 0.2), count: 256))
        #expect(yellow.base.contrast(with: MusicArtworkPalette.white) >= 4.5)
        #expect(MusicArtworkPalette.make(from: []) == .neutral)
    }
}
