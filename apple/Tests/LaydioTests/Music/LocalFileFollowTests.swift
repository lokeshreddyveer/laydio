import Foundation
import Testing
@testable import Laydio

/// A local song's id is a digest of its path, so renaming the file changes the id. Everything the person set on the song has to follow it.
@MainActor @Suite(.serialized) struct LocalFileFollowTests {
    private func local(_ id: String, _ title: String = "Song") -> MusicTrack {
        MusicTrack(id: id, providerID: MusicStatsRules.localProviderID, title: title, durationMs: 180_000, artists: [MusicArtistRef(id: "a", name: "Ada")])
    }

    private func hub() throws -> (MusicHub, URL, String) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("file-follow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "filefollow.\(UUID().uuidString)"
        let hub = MusicHub(directory: root, defaults: try #require(TestDefaults.make(suite)))
        hub.player.stopAndClear()
        return (hub, root, suite)
    }

    @Test func marksChosenMatchesLyricsAndTheQueueAllFollowARenamedFile() async throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let old = local("old"), new = local("new"), other = local("other", "Other")
        MusicTrackMarkStore.shared.edit(old.uid) { $0.skipIntro = 12 }
        let source = MusicAudioSource(id: "yt1", providerID: "youtube", title: "Song", artist: "Ada", durationMs: 180_000, externalURL: nil, confidence: 1)
        hub.matchOverrides.choose(source, for: old)
        let lyricsDir = root.appendingPathComponent("Lyrics", isDirectory: true)
        let disk = MusicLyricsDiskStore(directory: lyricsDir)
        var pinned = MusicLyrics(); pinned.plain = "la la"; pinned.pinned = true; pinned.offsetMs = 250
        await disk.write(key: old.uid, lyrics: pinned, fetchedAt: Date())
        _ = hub.player.enqueue([other, old])

        await hub.applyFileMoves([old.uid: new])

        #expect(MusicTrackMarkStore.shared.mark(for: new.uid).skipIntro == 12)
        #expect(MusicTrackMarkStore.shared.mark(for: old.uid).isEmpty)
        #expect(hub.matchOverrides.hasOverride(for: new) && !hub.matchOverrides.hasOverride(for: old))
        let moved = await disk.read(key: new.uid)
        #expect(moved?.lyrics?.pinned == true && moved?.lyrics?.offsetMs == 250, "pinned lyrics and their offset")
        #expect(await disk.read(key: old.uid) == nil)
        #expect(hub.player.queue.map(\.uid) == [other.uid, new.uid], "the saved row points at the file that exists")
        MusicTrackMarkStore.shared.edit(new.uid) { $0.skipIntro = nil }
    }

    @Test func aMoveOntoAnIdThatAlreadyHasItsOwnKeepsTheOwn() async throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let old = local("old"), new = local("new")
        let a = MusicAudioSource(id: "a", providerID: "youtube", title: "A", artist: nil, durationMs: 1, externalURL: nil, confidence: 1)
        let b = MusicAudioSource(id: "b", providerID: "youtube", title: "B", artist: nil, durationMs: 1, externalURL: nil, confidence: 1)
        hub.matchOverrides.choose(a, for: old); hub.matchOverrides.choose(b, for: new)
        await hub.applyFileMoves([old.uid: new])
        #expect(hub.matchOverrides.override(for: new)?.sourceID == "b")
        let lyricsDir = root.appendingPathComponent("Lyrics", isDirectory: true)
        let disk = MusicLyricsDiskStore(directory: lyricsDir)
        var l1 = MusicLyrics(); l1.plain = "old words"; var l2 = MusicLyrics(); l2.plain = "new words"
        await disk.write(key: old.uid, lyrics: l1, fetchedAt: Date()); await disk.write(key: new.uid, lyrics: l2, fetchedAt: Date())
        await hub.lyrics.follow([old.uid: new.uid])
        let kept = await disk.read(key: new.uid)
        #expect(kept?.lyrics?.plain == "new words")
    }

    @Test func theRenamesStayOnDiskUntilEveryStoreHasFollowed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pending-moves-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = MusicPendingMoves(directory: root)
        first.add(old: "local:a", from: "/Music/x/a.mp3", to: "/Music/a.mp3", root: "/Music")
        first.add(old: "local:b", from: "/Music/x/b.mp3", to: "/Music/b.mp3", root: "/Music")
        first.flush()
        // The app quit before the rescan finished: the next launch finds the same list.
        let second = MusicPendingMoves(directory: root)
        #expect(Set(second.moves.keys) == ["local:a", "local:b"] && second.moves["local:a"]?.to == "/Music/a.mp3")
        second.remove(["local:a"])
        #expect(Set(MusicPendingMoves(directory: root).moves.keys) == ["local:b"], "only the finished entry leaves the journal")
        second.remove(["local:b"])
        #expect(MusicPendingMoves(directory: root).moves.isEmpty)
    }

    private func pending(_ from: String = "/Music/x/a.mp3", _ to: String = "/Music/a.mp3", age: TimeInterval = 0) -> MusicPendingMoves.Pending {
        .init(from: from, to: to, root: "/Music", at: Date(timeIntervalSinceNow: -age))
    }
    private func verdict(_ p: MusicPendingMoves.Pending, files: Set<String>, indexed: Bool) -> MusicPendingMoves.Outcome {
        MusicPendingMoves.outcome(p, now: Date(), indexed: indexed, exists: { files.contains($0) })
    }

    @Test func aRenameIsFollowedOnlyWhenItsFileMovedAndIsListed() {
        let p = pending()
        #expect(verdict(p, files: ["/Music", "/Music/a.mp3"], indexed: true) == .follow)
        #expect(verdict(p, files: ["/Music", "/Music/a.mp3"], indexed: false) == .keep, "moved, but the rescan has not listed it: wait")
    }

    @Test func aConfirmedMoveSurvivesAnotherFileTakingItsOldName() {
        // P moved to Q, then R moved to P: P exists again, but the first move did happen.
        var p = pending("/Music/p.mp3", "/Music/q.mp3")
        let files: Set<String> = ["/Music", "/Music/p.mp3", "/Music/q.mp3"]
        #expect(verdict(p, files: files, indexed: true) == .drop, "unconfirmed: the old name is taken, so nothing is followed")
        p.moved = true
        #expect(verdict(p, files: files, indexed: true) == .follow)
        #expect(verdict(p, files: files, indexed: false) == .keep)
    }

    @Test func markingAMoveIsKeptOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("moves-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = MusicPendingMoves(directory: root)
        first.add(old: "local:a", from: "/Music/a.mp3", to: "/Music/b.mp3", root: "/Music")
        first.markMoved("local:a")
        first.markMoved("local:missing")
        #expect(MusicPendingMoves(directory: root).moves["local:a"]?.moved == true)
        #expect(MusicPendingMoves(directory: root).moves["local:missing"] == nil)
    }

    @Test func aMoveThatNeverHappenedIsDroppedAndNeverFollowedToAnotherSong() {
        let p = pending()
        // Skipped because the target name was taken: the old file is still there and another song sits at the target.
        #expect(verdict(p, files: ["/Music", "/Music/x/a.mp3", "/Music/a.mp3"], indexed: true) == .drop)
        // Never moved and nothing at the target either.
        #expect(verdict(p, files: ["/Music", "/Music/x/a.mp3"], indexed: false) == .drop)
        // Moved, then deleted.
        #expect(verdict(p, files: ["/Music"], indexed: false) == .drop)
    }

    @Test func aFolderThatCannotBeReachedKeepsItsRenamesForLater() {
        #expect(verdict(pending(), files: [], indexed: false) == .keep, "the drive is unplugged")
    }

    @Test func anOldEntryIsDropped() {
        #expect(verdict(pending(age: MusicPendingMoves.maxAge + 60), files: ["/Music", "/Music/a.mp3"], indexed: true) == .drop)
    }

    @Test func aRenameThatOnlyChangesCaseIsNotTakenForOneThatNeverHappened() {
        let p = pending("/Music/Song.mp3", "/Music/song.mp3")
        #expect(verdict(p, files: ["/Music", "/Music/Song.mp3", "/Music/song.mp3"], indexed: true) == .follow)
    }

    @Test func aRenameThatFreesANameGoesBeforeTheOneThatTakesIt() {
        // "A" takes the name "M" is leaving, so "M" goes first although it sorts after.
        let order = MusicPendingMoves.dependencyOrder(["A": "M", "M": "N"]).map(\.old)
        #expect(order == ["M", "A"])
        #expect(MusicPendingMoves.dependencyOrder(["A": "A"]).isEmpty)
        let swap = MusicPendingMoves.dependencyOrder(["A": "B", "B": "A"])
        #expect(swap.count == 2, "a swap has no safe first step but nothing is lost from the list")
    }

    @Test func twoRenamesWhereOneTakesTheNameTheOtherLeavesKeepBothSongsData() async throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        // The file at P moves to Q, and the file at R moves into the name P had.
        let p = local("P", "First"), q = local("Q", "First"), r = local("R", "Second"), p2 = local("P", "Second")
        MusicTrackMarkStore.shared.edit(p.uid) { $0.skipIntro = 11 }
        MusicTrackMarkStore.shared.edit(r.uid) { $0.skipIntro = 22 }
        let a = MusicAudioSource(id: "a", providerID: "youtube", title: "A", artist: nil, durationMs: 1, externalURL: nil, confidence: 1)
        let b = MusicAudioSource(id: "b", providerID: "youtube", title: "B", artist: nil, durationMs: 1, externalURL: nil, confidence: 1)
        hub.matchOverrides.choose(a, for: p); hub.matchOverrides.choose(b, for: r)
        let disk = MusicLyricsDiskStore(directory: root.appendingPathComponent("Lyrics", isDirectory: true))
        var lp = MusicLyrics(); lp.plain = "first words"; var lr = MusicLyrics(); lr.plain = "second words"
        await disk.write(key: p.uid, lyrics: lp, fetchedAt: Date()); await disk.write(key: r.uid, lyrics: lr, fetchedAt: Date())
        hub.library.toggleLike(p); hub.library.toggleLike(r)

        await hub.applyFileMoves([p.uid: q, r.uid: p2])

        #expect(MusicTrackMarkStore.shared.mark(for: q.uid).skipIntro == 11, "the first song's mark followed it to Q")
        #expect(MusicTrackMarkStore.shared.mark(for: p.uid).skipIntro == 22, "the second song's mark took over P without overwriting the first's")
        #expect(hub.matchOverrides.override(for: q)?.sourceID == "a")
        #expect(hub.matchOverrides.override(for: p)?.sourceID == "b")
        let atQ = await disk.read(key: q.uid), atP = await disk.read(key: p.uid)
        #expect(atQ?.lyrics?.plain == "first words" && atP?.lyrics?.plain == "second words")
        #expect(Set(hub.library.liked.map(\.uid)) == [q.uid, p.uid])
        MusicTrackMarkStore.shared.edit(q.uid) { $0.skipIntro = nil }; MusicTrackMarkStore.shared.edit(p.uid) { $0.skipIntro = nil }
    }

    @Test func aQueueRowKeepsItsPlaceAndMarkersWhenItsFileMoves() {
        var q = MusicQueue()
        let old = local("old"), new = local("new")
        _ = q.addToQueue([old])
        let id = q.entries.first?.id
        let first = q.follow([old.uid: new])
        #expect(first)
        #expect(q.entries.first?.id == id && q.entries.first?.track.uid == new.uid)
        let second = q.follow([old.uid: new])
        #expect(!second, "nothing left to change")
    }

    @Test func theOrderShuffleWasTurnedOnFromFollowsToo() {
        var q = MusicQueue()
        let old = local("old"), new = local("new"), other = local("other", "Other")
        _ = q.addToQueue([other, old])
        q.setShuffle(true)
        #expect(q.preShuffle != nil)
        _ = q.follow([old.uid: new])
        #expect(q.preShuffle?.contains { $0.track.uid == old.uid } == false, "turning shuffle off must not bring the old path back")
        #expect(q.preShuffle?.contains { $0.track.uid == new.uid } == true)
    }
}
