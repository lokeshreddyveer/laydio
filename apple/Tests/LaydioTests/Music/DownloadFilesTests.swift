import Foundation
import Testing
@testable import Laydio

@Suite("Downloads: files on disk")
struct DownloadFilesTests {
    private func tempDir(_ name: String) -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private func song(_ id: String = "a", _ title: String = "Song") -> MusicTrack {
        MusicTrack(id: id, providerID: "p", title: title, durationMs: 1, artists: [MusicArtistRef(id: "", name: "Singer")])
    }

    @Test func anAudioFileWithNoSidecarIsNotOverwritten() {
        let t = song()
        let first = MusicDownloads.fileName(for: t, ext: "m4a")
        let name = MusicDownloads.freeName(for: t, ext: "m4a", taken: [], own: nil) { $0 == first }
        #expect(name != first)
        #expect(name.hasSuffix(".m4a"))
    }

    @Test func aTracksOwnEarlierFileMayBeReplaced() {
        let t = song()
        let first = MusicDownloads.fileName(for: t, ext: "m4a")
        #expect(MusicDownloads.freeName(for: t, ext: "m4a", taken: [], own: first) { $0 == first } == first)
    }

    @Test func aNameAnotherListedTrackUsesIsSkipped() {
        let t = song()
        let first = MusicDownloads.fileName(for: t, ext: "m4a")
        #expect(MusicDownloads.freeName(for: t, ext: "m4a", taken: [first], own: nil) { _ in false } != first)
    }

    @Test func aSidecarThatCannotBeWrittenLeavesNoHiddenAudio() throws {
        let dir = tempDir("dl-install"); defer { try? FileManager.default.removeItem(at: dir) }
        let staged = dir.appendingPathComponent("staged")
        try Data([1, 2, 3]).write(to: staged)
        let dest = dir.appendingPathComponent("Song.m4a")
        let nowhere = dir.appendingPathComponent("missing-folder/Song.m4a.track.json")
        #expect(throws: (any Error).self) { try MusicDownloads.install(staged: staged, at: dest, sidecar: Data("{}".utf8), sidecarURL: nowhere) }
        #expect(!FileManager.default.fileExists(atPath: dest.path), "audio nobody can list must not stay on disk")
    }

    @Test func installWritesBothFiles() throws {
        let dir = tempDir("dl-install-ok"); defer { try? FileManager.default.removeItem(at: dir) }
        let staged = dir.appendingPathComponent("staged")
        try Data([1, 2, 3]).write(to: staged)
        let dest = dir.appendingPathComponent("Song.m4a")
        try MusicDownloads.install(staged: staged, at: dest, sidecar: Data("{}".utf8), sidecarURL: dir.appendingPathComponent("Song.m4a.track.json"))
        #expect(FileManager.default.fileExists(atPath: dest.path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Song.m4a.track.json").path))
    }

    @Test @MainActor func aSidecarThatCannotBeReadIsKeptWithItsAudio() throws {
        let dir = tempDir("dl-corrupt"); defer { try? FileManager.default.removeItem(at: dir) }
        let audio = dir.appendingPathComponent("Song.m4a"), sidecar = dir.appendingPathComponent("Song.m4a" + ".track.json")
        try Data([1, 2, 3]).write(to: audio)
        try Data("not json".utf8).write(to: sidecar)
        let d = MusicDownloads(resolver: MusicStreamResolver(registry: MusicRegistry(defaults: TestDefaults.make("dl.\(UUID().uuidString)")!)), directory: dir)
        #expect(d.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: sidecar.path), "an unreadable sidecar is not deleted")
        #expect(FileManager.default.fileExists(atPath: audio.path))
    }
}
