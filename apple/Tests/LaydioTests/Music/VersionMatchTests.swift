import Foundation
import Testing
@testable import Laydio

@Suite("Language and album versions of a song")
struct MusicVersionMatchTests {
    private func telugu() -> MusicTrack {
        var t = MusicTrack(id: "x", providerID: "jiosaavn", title: "Balapam Patti", durationMs: 290_000,
                           artists: [MusicArtistRef(id: "a", name: "Ilaiyaraaja")], album: MusicAlbumRef(id: "1", title: "Bobbili Raja"))
        t.hints = MusicProviderHints(year: 1990, language: "telugu")
        return t
    }

    @Test func aCandidateThatSaysTamilLosesToTheTeluguRecording() {
        let t = telugu()
        let right = MusicVersionMatch.factor(track: t, candidateTitle: "Balapam Patti", candidateArtist: nil, candidateAlbum: "Bobbili Raja")
        let tamil = MusicVersionMatch.factor(track: t, candidateTitle: "Balapam Patti (Tamil Version)", candidateArtist: nil, candidateAlbum: "Valiban")
        #expect(right == 1)
        #expect(tamil < 0.6)
    }

    @Test func aTitleInTamilLettersIsNotTelugu() {
        #expect(MusicVersionMatch.factor(track: telugu(), candidateTitle: "பாலப்பம் பட்டி", candidateArtist: nil, candidateAlbum: nil) < 0.6)
    }

    @Test func aSongWithNoStatedLanguageIsNeverMarkedDown() {
        var t = telugu(); t.hints = nil
        #expect(MusicVersionMatch.factor(track: t, candidateTitle: "Balapam Patti Tamil", candidateArtist: nil, candidateAlbum: "Bobbili Raja") == 1)
    }

    @Test func anotherAlbumIsOnlyANudge() {
        let f = MusicVersionMatch.factor(track: telugu(), candidateTitle: "Balapam Patti", candidateArtist: nil, candidateAlbum: "Ilaiyaraaja Hits")
        #expect(f > 0.85 && f < 1)
    }
}

@Suite("Kissme Hello: the Telugu recording beats its Tamil version")
struct KissmeHelloMatchTests {
    private func wanted() -> MusicTrack {
        var t = MusicTrack(id: "PUGFHzIS", providerID: "jiosaavn", title: "Kissme Hello", durationMs: 270_000,
                           artists: [MusicArtistRef(id: "1", name: "S. P. Balasubrahmanyam"), MusicArtistRef(id: "2", name: "K. S. Chithra")],
                           album: MusicAlbumRef(id: "9", title: "Shiva"))
        t.hints = MusicProviderHints(year: 1989, language: "telugu")
        return t
    }

    @Test func theTeluguRecordingScoresHigher() {
        let telugu = MusicAudioSource(id: "EoiFL97Ag5E", providerID: "ytm", title: "Kissme Hello", artist: "S.P.Balasubramanyam & Chitra", album: "Shiva",
                                      durationMs: 271_000, confidence: 0.8)
        let tamil = MusicAudioSource(id: "OZ3FcfvI2Xw", providerID: "ytm", title: "Kiss Me", artist: "Ilaiyaraaja, S.P. Balasubrahmanyam & K.S. Chithra", album: "Udhayam (Original Motion Picture Soundtrack)",
                                     durationMs: 266_000, confidence: 0.8)
        let a = MusicStreamResolver.score(track: wanted(), candidate: telugu), b = MusicStreamResolver.score(track: wanted(), candidate: tamil)
        #expect(a > b, "telugu \(a) tamil \(b)")
    }

    @Test func withNoAlbumOnTheCandidateTheTeluguStillWins() {
        let telugu = MusicAudioSource(id: "EoiFL97Ag5E", providerID: "ytm", title: "Kissme Hello", artist: "S.P.Balasubramanyam & Chitra", album: nil,
                                      durationMs: 271_000, confidence: 0.8)
        let tamil = MusicAudioSource(id: "OZ3FcfvI2Xw", providerID: "ytm", title: "Kiss Me", artist: "Ilaiyaraaja, S.P. Balasubrahmanyam & K.S. Chithra", album: nil,
                                     durationMs: 266_000, confidence: 0.8)
        let a = MusicStreamResolver.score(track: wanted(), candidate: telugu), b = MusicStreamResolver.score(track: wanted(), candidate: tamil)
        #expect(a > b, "telugu \(a) tamil \(b)")
    }

    @Test func aDifferentSpellingOfTheSingersIsStillTheirRecording() {
        let telugu = MusicAudioSource(id: "EoiFL97Ag5E", providerID: "ytm", title: "Kissme Hello", artist: "S.P.Balasubramanyam & Chitra", album: nil,
                                      durationMs: 271_000, confidence: 0.8)
        #expect(MusicCandidateRules.sharesArtist(track: wanted(), candidateArtist: telugu.artist, candidateTitle: telugu.title) == true)
        #expect(MusicCandidateRules.evaluate(track: wanted(), candidate: telugu).isAccepted)
    }

    @Test func twoDifferentSingersAreNotMerged() {
        #expect(MusicCandidateRules.sharesArtist(track: wanted(), candidateArtist: "Sid Sriram & Shreya Ghoshal", candidateTitle: "Kissme Hello") == false)
    }
}
