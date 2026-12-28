import Testing
import Foundation
@testable import Laydio

private func song(_ id: String, _ title: String, provider: String = "youtube-music") -> MusicTrack {
    MusicTrack(id: id, providerID: provider, title: title, durationMs: 200_000, artists: [MusicArtistRef(id: "a", name: "A")], album: nil)
}

@MainActor
struct SmartOfflinePlanTests {
    @Test func songsPlayedOftenAndRecentlyOutrankASingleLike() {
        let now = Date()
        let hist = [PlayRecord(track: song("1", "Often"), at: now, playedMs: 120_000), PlayRecord(track: song("1", "Often"), at: now, playedMs: 120_000),
                    PlayRecord(track: song("2", "Once"), at: now, playedMs: 120_000)]
        let r = MusicSmartOfflinePlan.wanted(liked: [song("3", "Liked")], history: hist, now: now, isBlocked: { _ in false })
        #expect(r.map(\.track.title) == ["Often", "Liked", "Once"])
    }

    @Test func skippedSongsLocalFilesAndBlockedAreNotWanted() {
        let now = Date()
        let hist = [PlayRecord(track: song("1", "Skipped"), at: now, playedMs: 5_000),
                    PlayRecord(track: song("2", "Mine", provider: LocalFilesProvider.providerID), at: now, playedMs: 200_000),
                    PlayRecord(track: song("3", "Blocked"), at: now, playedMs: 200_000),
                    PlayRecord(track: song("4", "Fine"), at: now, playedMs: 200_000)]
        let r = MusicSmartOfflinePlan.wanted(liked: [], history: hist, now: now, isBlocked: { $0.id == "3" })
        #expect(r.map(\.track.title) == ["Fine"])
    }

    @Test func theLeastWantedAreRemovedFirstAndOnlyAsFarAsNeeded() {
        let m: [(uid: String, bytes: Int64, score: Double)] = [("a", 100, 5), ("b", 100, 1), ("c", 100, 3)]
        #expect(MusicSmartOfflinePlan.evictions(managed: m, limit: 250) == ["b"])
        #expect(MusicSmartOfflinePlan.evictions(managed: m, limit: 100) == ["b", "c"])
        #expect(MusicSmartOfflinePlan.evictions(managed: m, limit: 1000).isEmpty)
    }

    @Test func roomCountsWhatIsSavedAndWhatIsWaiting() {
        let mb: Int64 = 1024 * 1024
        #expect(MusicSmartOfflinePlan.room(limit: 80 * mb, used: 0, queued: 0) == 10)
        #expect(MusicSmartOfflinePlan.room(limit: 80 * mb, used: 40 * mb, queued: 2) == 3)
        #expect(MusicSmartOfflinePlan.room(limit: 80 * mb, used: 90 * mb, queued: 0) == 0)
    }

    @Test func itIsOffUntilSwitchedOn() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("so-" + UUID().uuidString, isDirectory: true)
        let hub = MusicHub(directory: dir, defaults: TestDefaults.make("so-" + UUID().uuidString)!)
        #expect(hub.smartOffline.isOn == false)
        #expect(hub.smartOffline.wifiOnly == true)
        #expect(hub.smartOffline.limitGB == 2)
    }
}

struct YouTubeListLinkTests {
    @Test func readsPlaylistAndAlbumLinks() {
        #expect(YouTubeListLink.parse("https://www.youtube.com/playlist?list=PLabcdefghijk123")?.id == "PLabcdefghijk123")
        #expect(YouTubeListLink.parse("music.youtube.com/playlist?list=OLAK5uy_abcdefghij")?.id == "OLAK5uy_abcdefghij")
        #expect(YouTubeListLink.parse("Listen: https://youtube.com/watch?v=xyz&list=PLabcdefghijk123.")?.id == "PLabcdefghijk123")
    }

    @Test func refusesWhatIsNotAShareableList() {
        #expect(YouTubeListLink.parse("https://www.youtube.com/watch?v=dQw4w9WgXcQ") == nil)
        #expect(YouTubeListLink.parse("https://www.youtube.com/watch?v=x&list=RDdQw4w9WgXcQ") == nil)     // a mix
        #expect(YouTubeListLink.parse("https://www.youtube.com/playlist?list=WL") == nil)
        #expect(YouTubeListLink.parse("https://example.com/playlist?list=PLabcdefghijk123") == nil)
        #expect(YouTubeListLink.parse("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M") == nil)
    }
}

struct SharePlayStateTests {
    @Test func theQueueIsCutAndStrippedToFitAMessage() {
        var t = song("0", "S0"); t.thumbnails = [MusicThumbnail(url: "https://x/y.jpg")]
        let tracks = (0..<80).map { i -> MusicTrack in var s = song("\(i)", "S\(i)"); s.thumbnails = t.thumbnails; return s }
        let snap = MusicQueue.Snapshot(tracks: tracks, index: 10, shuffle: false, repeatMode: .off, position: 5)
        let cut = MusicSharePlayState.trimmed(snap)
        #expect(cut.tracks.count == MusicSharePlayState.maxTracks)
        #expect(cut.tracks.first?.title == "S10" && cut.index == 0)
        #expect(cut.tracks.allSatisfy { $0.thumbnails.isEmpty })
    }

    @Test func aLiveQueueKeepsItsSongsAfterTheCut() {
        var q = MusicQueue()
        q.replace(with: (0..<80).map { song("\($0)", "S\($0)") }, startAt: 10)
        let cut = MusicSharePlayState.trimmed(q.snapshot(position: 3))
        let received = MusicQueue(snapshot: cut)
        #expect(received.count == MusicSharePlayState.maxTracks)
        #expect(received.current?.track.title == "S10")
    }

    @Test func thePlaceMovesOnOnlyWhilePlaying() {
        let snap = MusicQueue.Snapshot(tracks: [song("1", "a")], index: 0, shuffle: false, repeatMode: .off, position: 0)
        var s = MusicSharePlayState(sender: "x", stamp: 100, trackUID: "p:1", isPlaying: true, position: 10, snapshot: snap)
        #expect(s.place(now: 104) == 14)
        s.isPlaying = false
        #expect(s.place(now: 104) == 10)
    }
}

@MainActor
struct VoiceCommandTests {
    @Test func theNewCommandsAreKnownAndScoped() {
        #expect(MusicCommandName(rawValue: "playSong")?.takesArgument == true)
        #expect(MusicCommandName.playSong.scope == .library && MusicCommandName.identifySong.scope == .control)
        #expect(!MusicAutomationSource.link.defaultScopes.contains(MusicCommandName.identifySong.scope), "a link never starts the microphone by default")
    }

    @Test func aSongOrArtistNeedsAName() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vc-" + UUID().uuidString, isDirectory: true)
        let hub = MusicHub(directory: dir, defaults: TestDefaults.make("vc-" + UUID().uuidString)!)
        let r = MusicAutomation.perform(MusicCommandCall(name: "playSong", argument: "  "), from: .palette, hub: hub)
        #expect(r.ok == false)
    }

    @Test func aSongThePersonAlreadyHasIsFoundBeforeAnySearch() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vc-" + UUID().uuidString, isDirectory: true)
        let hub = MusicHub(directory: dir, defaults: TestDefaults.make("vc-" + UUID().uuidString)!)
        hub.library.toggleLike(song("9", "Kissme Hello"))
        #expect(MusicVoice.ownMatch("kissme hello", hub: hub)?.id == "9")
        #expect(MusicVoice.ownMatch("something else", hub: hub) == nil)
    }
}

struct SharedSnapshotTests {
    @Test func theLivePlaceFollowsTheClockOnlyWhilePlaying() {
        var s = LaydioNowPlayingSnapshot(hasTrack: true, isPlaying: true, position: 30, duration: 200, stamp: 1000)
        #expect(s.livePosition(at: Date(timeIntervalSince1970: 1010)) == 40)
        #expect(s.livePosition(at: Date(timeIntervalSince1970: 5000)) == 200)       // never past the end
        s.isPlaying = false
        #expect(s.livePosition(at: Date(timeIntervalSince1970: 1010)) == 30)
    }

    @Test func aSnapshotAndQuickItemsSurviveTheirFiles() throws {
        let s = LaydioNowPlayingSnapshot(hasTrack: true, trackID: "p:1", title: "T", artist: "A", isPlaying: true, liked: true, position: 5, duration: 100, stamp: 1)
        #expect(try JSONDecoder().decode(LaydioNowPlayingSnapshot.self, from: JSONEncoder().encode(s)) == s)
        let q = [LaydioQuickItem(kind: .playlist, ident: "abc", title: "Mix"), LaydioQuickItem(kind: .liked, title: "Liked")]
        #expect(try JSONDecoder().decode([LaydioQuickItem].self, from: JSONEncoder().encode(q)) == q)
        #expect(q.map(\.id) == ["playlist:abc", "liked:"])
    }
}
