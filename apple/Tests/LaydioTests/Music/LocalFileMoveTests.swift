import Testing
import Foundation
@testable import Laydio

/// A local song's id is a digest of its path. When the app renames the file, the likes, playlists and history that held the old song must follow it.
@MainActor
struct LocalFileMoveTests {
    private func local(_ id: String, _ title: String) -> MusicTrack {
        MusicTrack(id: id, providerID: MusicStatsRules.localProviderID, title: title, durationMs: 180_000, artists: [MusicArtistRef(id: "a", name: "Ada")])
    }

    @Test func likesPlaylistsAndHistoryFollowARenamedFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("file-move-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        let old = local("old", "Song"), other = local("other", "Other"), new = local("new", "Song")
        lib.toggleLike(old)
        let list = lib.createPlaylist(name: "Mix", tracks: [other, old])
        lib.recordPlay(old, playedMs: 120_000)

        lib.followLocalFiles([old.uid: new])

        #expect(lib.liked.map(\.uid) == [new.uid])
        #expect(lib.playlist(id: list.id)?.tracks.map(\.uid) == [other.uid, new.uid], "the song keeps its place in the playlist")
        #expect(lib.history.map(\.track.uid) == [new.uid])
        #expect(lib.addedAt(.song, new.uid) != nil && lib.addedAt(.song, old.uid) == nil, "the date it was liked moves with it")
    }

    @Test func aMoveOntoASongAlreadyThereDoesNotDuplicateIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("file-move-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        let old = local("old", "Song"), new = local("new", "Different Name")
        lib.toggleLike(old); lib.toggleLike(new)
        #expect(lib.liked.count == 2)
        lib.followLocalFiles([old.uid: new])
        #expect(lib.liked.map(\.uid) == [new.uid], "got \(lib.liked.map(\.uid))")
    }

    @Test func theLaterDateStaysWhenBothSongsHadOne() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("file-move-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        let old = local("old", "Song"), new = local("new", "Different Name")
        lib.toggleLike(old)
        Thread.sleep(forTimeInterval: 0.01)
        lib.toggleLike(new)
        let newDate = lib.addedAt(.song, new.uid)
        lib.followLocalFiles([old.uid: new])
        #expect(lib.addedAt(.song, new.uid) == newDate, "the renamed file does not take the older date")
    }
}
