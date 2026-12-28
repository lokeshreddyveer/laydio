import Foundation
import Testing
@testable import Laydio

@Suite("Rebuildable caches stay out of backups")
struct BackupExclusionTests {
    private func excluded(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) ?? false
    }

    @Test func karaokeCacheFolderIsExcluded() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("karaoke-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = MusicKaraokeCache(directory: dir)
        #expect(excluded(dir))
    }

    @Test func artworkCacheFolderIsExcluded() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("art-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = MusicArtworkStore(directory: dir)
        #expect(excluded(dir))
    }

    @Test func fieldDecisionsAreForgotten() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dec-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("{}".utf8).write(to: url)
        let store = MusicFieldDecisionStore(url: url)
        store.clear()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@MainActor
@Suite("The privacy wipe leaves no activity files")
struct WipeLeavesNothingTests {
    @Test func resumeFoldersAndRulesAreRemoved() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wipe-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(5))
        let t = MusicTrack(id: "1", providerID: "audius", title: "T", durationMs: 600_000, artists: [MusicArtistRef(id: "a", name: "A")])
        lib.rememberResume(t, position: 300, duration: 600, minMinutes: 1)
        lib.playlistFolders.create("Private")
        lib.flush()
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("resume.json").path))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("playlistFolders.json").path))
        lib.clearAll(keepSettings: true)
        lib.flush()
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("resume.json").path))
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("playlistFolders.json").path))
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("smartRules.json").path))
        #expect(lib.playlistFolders.folders.isEmpty)
    }
}
