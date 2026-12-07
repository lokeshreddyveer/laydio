import Foundation
import Testing
@testable import Laydio

// The detail pages' touch pieces that are plain values: the hero's sizes, the leading-edge Back swipe, and the keys of the reorder sheet.

@Suite("Detail hero") struct DetailHeroTests {
    @Test func phonePicturesStayInsideTheColumnAndKeepTheirCaps() {
        for w in [320.0, 358, 390, 430] {
            let square = LaydioHeroMetrics.side(.square, width: w, wide: false)
            #expect(square <= w && square <= 340 && square > w * 0.6)
            #expect(LaydioHeroMetrics.side(.round, width: w, wide: false) <= 230)
            #expect(LaydioHeroMetrics.side(.poster, width: w, wide: false) * 1.5 < w * 0.8)   // a poster leaves room for the words under it
        }
        #expect(LaydioHeroMetrics.side(.banner, width: 390, wide: false) == 390)
        #expect(LaydioHeroMetrics.side(.none, width: 390, wide: true) == 0)
    }

    @Test func iPadPicturesAreBoundedNotStretched() {
        for w in [700.0, 1032, 1366] {
            let s = LaydioHeroMetrics.side(.square, width: w, wide: true)
            #expect(s >= 220 && s <= 320)
            #expect(LaydioHeroMetrics.side(.poster, width: w, wide: true) <= 240)
        }
    }

    @Test func badWidthsGiveNoPicture() {
        #expect(LaydioHeroMetrics.side(.square, width: .infinity, wide: false) == 0)
        #expect(LaydioHeroMetrics.side(.square, width: -10, wide: false) == 0)
        #expect(LaydioHeroMetrics.pictureHeight(.banner, width: .nan, wide: false) == 0)
    }

    @Test func posterSitsOverTheLowerHalfOfTheStill() {
        let still = LaydioHeroMetrics.pictureHeight(.poster, width: 390, wide: false)
        let poster = LaydioHeroMetrics.side(.poster, width: 390, wide: false) * 1.5
        let lift = LaydioHeroMetrics.posterLift(pictureHeight: still, posterHeight: poster)
        #expect(lift < still && lift + poster > still)
        #expect(LaydioHeroMetrics.posterLift(pictureHeight: 10, posterHeight: 400) == 16)
    }
}

@Suite("Edge swipe back") struct EdgeSwipeTests {
    @Test func farOrFlungSidewaysGoesBack() {
        #expect(LaydioEdgeSwipe.goesBack(dx: 120, dy: 10, predictedDX: 130))
        #expect(LaydioEdgeSwipe.goesBack(dx: 40, dy: 5, predictedDX: 260))
    }

    @Test func shortVerticalOrBackwardsDoesNot() {
        #expect(!LaydioEdgeSwipe.goesBack(dx: 40, dy: 4, predictedDX: 60))
        #expect(!LaydioEdgeSwipe.goesBack(dx: 100, dy: 140, predictedDX: 200))   // a scroll that started at the edge
        #expect(!LaydioEdgeSwipe.goesBack(dx: -120, dy: 0, predictedDX: -300))
    }
}

@Suite("Playlist reorder keys") struct PlaylistReorderKeyTests {
    private func t(_ id: String) -> MusicTrack { MusicTrack(id: id, providerID: "p", title: id, durationMs: 1000, artists: []) }

    @Test func repeatedSongsGetTheirOwnRows() {
        let keys = LaydioReorderKeys.keyed([t("a"), t("b"), t("a"), t("a")]).map(\.key)
        #expect(Set(keys).count == 4)
        #expect(keys[0] != keys[2] && keys[2] != keys[3])
    }

    @Test func keysFollowTheOrder() {
        let items = LaydioReorderKeys.keyed([t("x"), t("y")])
        #expect(items.map(\.track.id) == ["x", "y"])
    }
}

@Suite("Album page columns") struct AlbumColumnTests {
    @Test func theMacKeepsOneColumn() {
        #if os(macOS)
        for c in MusicLayoutClass.allCases { #expect(!MusicSoundtrackPage.sideColumn(c)) }
        #else
        #expect(!MusicSoundtrackPage.sideColumn(.medium) && MusicSoundtrackPage.sideColumn(.expanded))
        #endif
    }
}

@Suite("Swipe rules")
struct LaydioSwipeTests {
    @Test func theAxisFollowsAClearLeanOnly() {
        #expect(LaydioSwipe.axis(dx: 4, dy: 3) == nil)
        #expect(LaydioSwipe.axis(dx: 30, dy: 10) == .horizontal)
        #expect(LaydioSwipe.axis(dx: 6, dy: -30) == .vertical)
        #expect(LaydioSwipe.axis(dx: 20, dy: 18) == nil)
    }

    @Test func aFlickCommitsAShortSwipeDoesNot() {
        #expect(LaydioSwipe.commits(translation: -40, predicted: -260, width: 390))   // quick and short
        #expect(!LaydioSwipe.commits(translation: -40, predicted: -60, width: 390))    // slow and short
        #expect(LaydioSwipe.commits(translation: -90, predicted: -90, width: 390))     // slow but far
        #expect(!LaydioSwipe.commits(translation: -40, predicted: 260, width: 390))    // flung the other way
    }

    @Test func theRubberBandStaysAttachedAndBounded() {
        #expect(LaydioSwipe.follow(30, limit: 200) == 30)
        let far = LaydioSwipe.follow(2_000, limit: 200)
        #expect(far < 200 && far > 100)
        #expect(LaydioSwipe.follow(-50, limit: 200) == -50)
    }

    @Test func upOpensOnlyWhenMostlyVertical() {
        #expect(LaydioSwipe.opensUp(dx: 4, dy: -60, predictedDY: -90))
        #expect(LaydioSwipe.opensUp(dx: 3, dy: -20, predictedDY: -200))
        #expect(!LaydioSwipe.opensUp(dx: 50, dy: -50, predictedDY: -90))
        #expect(!LaydioSwipe.opensUp(dx: 2, dy: 60, predictedDY: 90))
    }

    @Test func backNeedsAThirdOrAFling() {
        #expect(LaydioSwipe.goesBack(dx: 140, dy: 10, predictedDX: 150, width: 390))
        #expect(LaydioSwipe.goesBack(dx: 40, dy: 5, predictedDX: 260, width: 390))
        #expect(!LaydioSwipe.goesBack(dx: 40, dy: 4, predictedDX: 60, width: 390))
        #expect(!LaydioSwipe.goesBack(dx: 120, dy: 140, predictedDX: 150, width: 390))
    }
}

@Suite("Official audio for video uploads")
struct OfficialAudioForVideoTests {
    private func row(_ title: String, artist: String = "Ram Charan", ms: Int64, video: Bool? = nil, id: String = "v") -> MusicTrack {
        var t = MusicTrack(id: id, providerID: "ytmusic", title: title, durationMs: ms, artists: [MusicArtistRef(id: "a", name: artist)])
        t.isVideo = video
        return t
    }

    @Test func aFullVideoSongUploadIsTreatedAsAVideoEvenWhenNotFlagged() {
        #expect(MusicOfficialAudio.looksLikeVideo(row("Ra Rakumara Full Video Song || Govindudu Andarivadele Video Songs", ms: 278_000, video: false)))
        #expect(MusicOfficialAudio.looksLikeVideo(row("Chinni Chinni Aasalu (Official Video)", ms: 331_000)))
        #expect(!MusicOfficialAudio.looksLikeVideo(row("Choosa Choosa", ms: 216_000, video: false)))
    }

    @Test func theAudioTwinOfAVideoUploadIsFoundByTitleArtistAndLength() {
        let video = row("Ra Rakumara Full Video Song || Govindudu Andarivadele Video Songs || Ram Charan, Kajal", artist: "Junglee Music Telugu", ms: 278_000, video: false)
        let audio = row("Ra Rakumara", artist: "Ram Charan", ms: 275_000, video: false, id: "audio1")
        let other = row("Ra Rakumara (Remix)", ms: 276_000, video: false, id: "audio2")
        let twin = MusicOfficialAudio.choose(for: video, among: [other, audio])
        #expect(twin?.id == "audio1")
    }
}

@Suite("Crossfade skips songs that run on")
struct CrossfadeContinuityTests {
    private func song(_ n: Int?, disc: Int? = nil, album: String = "alb", provider: String = "p") -> MusicTrack {
        var t = MusicTrack(id: "s\(n ?? 0)", providerID: provider, title: "s", durationMs: 200_000, artists: [MusicArtistRef(id: "a", name: "A")], album: MusicAlbumRef(id: album, title: "Album"))
        t.trackNumber = n; t.discNumber = disc
        return t
    }

    @Test func nextTrackOfTheSameAlbumRunsOn() {
        #expect(MusicCrossfade.isContinuous(from: song(3), to: song(4)))
        #expect(!MusicCrossfade.isContinuous(from: song(3), to: song(6)))
        #expect(!MusicCrossfade.isContinuous(from: song(3), to: song(4, album: "other")))
        #expect(!MusicCrossfade.isContinuous(from: song(3, disc: 1), to: song(4, disc: 2)))
        #expect(!MusicCrossfade.isContinuous(from: song(nil), to: song(nil)))
    }
}
