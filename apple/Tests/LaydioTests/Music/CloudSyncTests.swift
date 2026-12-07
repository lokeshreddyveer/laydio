import Foundation
import Testing
@testable import Laydio

@Suite("iCloud sync rules")
struct MusicSyncMergeTests {
    private func e(_ at: Double, _ present: Bool = true, _ p: String = "x") -> MusicSyncEntry {
        MusicSyncEntry(at: Date(timeIntervalSince1970: at), present: present, payload: present ? Data(p.utf8) : nil)
    }

    @Test func theLaterChangeWins() {
        let r = MusicSyncMerge.resolve([["a": e(10, true, "old")], ["a": e(20, true, "new")]])
        #expect(r["a"]?.payload == Data("new".utf8))
    }

    @Test func aLaterRemovalBeatsAnEarlierAdd() {
        #expect(MusicSyncMerge.resolve([["a": e(10)], ["a": e(20, false)]])["a"]?.present == false)
        #expect(MusicSyncMerge.resolve([["a": e(30)], ["a": e(20, false)]])["a"]?.present == true)
    }

    @Test func aTieKeepsTheItem() {
        #expect(MusicSyncMerge.resolve([["a": e(10, false)], ["a": e(10)]])["a"]?.present == true)
    }

    @Test func aMissingItemBecomesARemovalOnlyWhenItWasKept() {
        let base: MusicSyncMap = ["gone": e(1), "aged": e(1)]
        let c = MusicSyncMerge.localChanges(current: [:], baseline: base, now: Date(timeIntervalSince1970: 50), retains: { $0 != "aged" })
        #expect(c["gone"]?.present == false)
        #expect(c["aged"] == nil)
    }

    @Test func aFirstSightedItemCountsFromWhenItWasAdded() {
        let c = MusicSyncMerge.localChanges(current: ["k": Data("v".utf8)], baseline: [:], now: Date(timeIntervalSince1970: 500),
                                            addedAt: { _ in Date(timeIntervalSince1970: 100) })
        #expect(c["k"]?.at == Date(timeIntervalSince1970: 100))
    }

    @Test func anOldRemovalIsForgotten() {
        let now = Date()
        let m: MusicSyncMap = ["old": MusicSyncEntry(at: now.addingTimeInterval(-200 * 86_400), present: false, payload: nil),
                               "new": MusicSyncEntry(at: now, present: false, payload: nil)]
        #expect(MusicSyncMerge.pruned(m, now: now).keys.sorted() == ["new"])
    }
}

@MainActor
@Suite("iCloud sync between two devices", .serialized)
struct MusicCloudSyncTests {
    private func track(_ n: String) -> MusicTrack {
        MusicTrack(id: n, providerID: "p", title: n, durationMs: 200_000, artists: [MusicArtistRef(id: "a", name: "A")], album: nil)
    }

    private struct Device {
        let lib: MusicLibrary
        let sync: MusicCloudSync
    }

    private func device(_ shared: URL) -> Device {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sync-dev-" + UUID().uuidString, isDirectory: true)
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        let sync = MusicCloudSync(kinds: lib.syncKinds(), stateURL: dir.appendingPathComponent("sync-state.json"))
        sync.use(folder: shared)
        sync.writeSpacing = 0
        return Device(lib: lib, sync: sync)
    }

    private func folder() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("sync-shared-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Both devices look at the shared folder until neither has anything new to say.
    private func settle(_ a: Device, _ b: Device) async {
        for _ in 0..<3 { await a.sync.sync(); await b.sync.sync() }
    }

    @Test func aLikeOnOneDeviceAppearsOnTheOther() async {
        let shared = folder(); let a = device(shared), b = device(shared)
        a.lib.toggleLike(track("one"))
        await settle(a, b)
        #expect(b.lib.liked.map(\.uid) == a.lib.liked.map(\.uid))
        #expect(b.lib.liked.count == 1)
    }

    @Test func anUnlikeTravelsAndTheSongDoesNotComeBack() async {
        let shared = folder(); let a = device(shared), b = device(shared)
        let t = track("one")
        a.lib.toggleLike(t)
        await settle(a, b)
        #expect(b.lib.liked.count == 1)
        try? await Task.sleep(for: .milliseconds(1100))
        b.lib.toggleLike(t)
        await settle(a, b)
        #expect(a.lib.liked.isEmpty)
        #expect(b.lib.liked.isEmpty)
    }

    @Test func playlistsAndPlaysMergeFromBothSides() async {
        let shared = folder(); let a = device(shared), b = device(shared)
        let p = a.lib.createPlaylist(name: "Road", tracks: [track("x"), track("y")])
        b.lib.recordPlay(track("z"), playedMs: 180_000)
        a.lib.recordPlay(track("w"), playedMs: 90_000)
        await settle(a, b)
        #expect(b.lib.playlist(id: p.id)?.tracks.count == 2)
        #expect(a.lib.history.count == 2 && b.lib.history.count == 2)
    }

    @Test func followsAndSavedAlbumsAndBlocksTravel() async {
        let shared = folder(); let a = device(shared), b = device(shared)
        a.lib.toggleFollow(MusicArtist(id: "ar1", providerID: "p", name: "Artist"))
        a.lib.toggleBlacklist(track("bad"))
        await settle(a, b)
        #expect(b.lib.followedArtists.count == 1)
        #expect(b.lib.blacklist == a.lib.blacklist && !b.lib.blacklist.isEmpty)
    }

    @Test func aNewDeviceReceivesTheWholeLibraryAndSendsNothingBack() async {
        let shared = folder(); let a = device(shared)
        for n in ["a", "b", "c"] { a.lib.toggleLike(track(n)) }
        await a.sync.sync()
        let fresh = device(shared)
        await settle(a, fresh)
        #expect(fresh.lib.liked.count == 3)
        #expect(a.lib.liked.count == 3)
    }
}

@MainActor
@Suite("Handoff between devices")
struct MusicHandoffTests {
    private func track(_ n: String) -> MusicTrack {
        MusicTrack(id: n, providerID: "p", title: n, durationMs: 200_000, artists: [MusicArtistRef(id: "a", name: "A")], album: nil)
    }

    @Test func theQueueAndPlaceSurviveTheTripThroughAFile() throws {
        let snap = MusicQueue.Snapshot(tracks: [track("a"), track("b"), track("c")], index: 1, shuffle: false, repeatMode: .off, position: 73)
        let state = MusicHandoffState(device: "D1", stamp: 100, position: 73, isPlaying: true, snapshot: snap)
        let data = try MusicJSONCoding.makeEncoder().encode(state)
        let back = try MusicJSONCoding.makeDecoder().decode(MusicHandoffState.self, from: data)
        #expect(back.snapshot.tracks.map(\.title) == ["a", "b", "c"])
        #expect(back.snapshot.index == 1 && back.position == 73 && back.device == "D1")
    }

    @Test func theResumePlaceAddsTheTimeThatPassedOnlyWhileItWasPlaying() {
        let snap = MusicQueue.Snapshot(tracks: [track("a")], index: 0, shuffle: false, repeatMode: .off, position: 50)
        let playing = MusicHandoffState(device: "D1", stamp: 1000, position: 50, isPlaying: true, snapshot: snap)
        var paused = playing; paused.isPlaying = false
        #expect(MusicHandoff.resumePosition(playing, now: 1030) == 80)
        #expect(MusicHandoff.resumePosition(paused, now: 1030) == 50)
        #expect(MusicHandoff.resumePosition(playing, now: 5000) == 199)   // never past the end of a 200 s song
    }

    @Test func otherDevicesFilesAreReadAndMineIsLeftOut() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("handoff-" + UUID().uuidString, isDirectory: true)
        let io = MusicSyncIO(folder: dir)
        let snap = MusicQueue.Snapshot(tracks: [track("a")], index: 0, shuffle: false, repeatMode: .off, position: 5)
        for d in ["ME", "OTHER"] {
            let st = MusicHandoffState(device: d, stamp: 10, position: 5, isPlaying: false, snapshot: snap, played: 9)
            #expect(io.writeRaw(MusicHandoff.fileName(device: d), try MusicJSONCoding.makeEncoder().encode(st)))
        }
        let others = MusicHandoff.readOthers(io: io, me: "ME")
        #expect(others.map(\.device) == ["OTHER"] && others.first?.played == 9)
    }

    @Test func aPlayerCarriesOnFromAnotherDevicesQueue() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("handoff-" + UUID().uuidString, isDirectory: true)
        let hub = MusicHub(directory: dir, defaults: UserDefaults(suiteName: "handoff-" + UUID().uuidString)!)
        let snap = MusicQueue.Snapshot(tracks: [track("a"), track("b"), track("c")], index: 1, shuffle: false, repeatMode: .off, position: 40)
        hub.player.continueFromHandoff(snap, position: 40)
        #expect(hub.player.queue.map(\.title) == ["a", "b", "c"])
        #expect(hub.player.current?.title == "b")
        hub.player.stop()
    }

    @Test func theSenderGivesNothingWhenNothingIsLoaded() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("handoff-" + UUID().uuidString, isDirectory: true)
        let hub = MusicHub(directory: dir, defaults: UserDefaults(suiteName: "handoff-" + UUID().uuidString)!)
        #expect(hub.player.handoffSnapshot() == nil)
    }
}
