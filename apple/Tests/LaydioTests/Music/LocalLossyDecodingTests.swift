import Testing
import Foundation
@testable import Laydio

@Suite("Local files: partly unreadable saved state") struct LocalLossyDecodingTests {
    private func entry(_ path: String) -> LocalEntry {
        LocalEntry(id: LocalLibraryIndex.trackID(path: path), folderID: "f", path: path, title: "T", artist: "A", album: "Al", trackNumber: nil, durationMs: 1000,
                   modified: Date(timeIntervalSince1970: 0), artworkFile: nil, ext: "mp3")
    }
    private func temp() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("lossy-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func oneUnreadableIndexRowKeepsTheOthersAndForcesARescan() throws {
        var index = LocalLibraryIndex(entries: [entry("/m/1.mp3"), entry("/m/2.mp3"), entry("/m/3.mp3")])
        index.scanVersion = LocalLibraryIndex.currentScanVersion
        index.folderStamps = ["f": ["/m": Date(timeIntervalSince1970: 5)]]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(index)) as? [String: Any])
        var rows = try #require(json["entries"] as? [[String: Any]])
        rows[1]["durationMs"] = "not a number"
        json["entries"] = rows
        let data = try JSONSerialization.data(withJSONObject: json)
        #expect((try? JSONDecoder().decode(LocalLibraryIndex.self, from: data)) == nil)
        let back = try #require(LocalLibraryIndex.recovering(from: data))
        #expect(back.entries.map(\.path) == ["/m/1.mp3", "/m/3.mp3"])
        #expect(back.scanVersion == nil && back.folderStamps == nil, "the next scan reads every file again, so the left-out song returns")
    }

    @Test func aCompleteIndexIsRecoveredAsItWas() throws {
        var index = LocalLibraryIndex(entries: [entry("/m/1.mp3")])
        index.scanVersion = 7
        let back = try #require(LocalLibraryIndex.recovering(from: JSONEncoder().encode(index)))
        #expect(back.entries.count == 1 && back.scanVersion == 7)
    }

    @Test func oneUnreadableJournalRecordKeepsTheOthersAndTheOriginalFile() throws {
        let dir = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let good = [MusicChangeRecord(kind: .tags, path: "/a", oldPath: "/a", backupFile: "x.mp3", summary: "one"), MusicChangeRecord(kind: .rename, path: "/b", oldPath: "/c", backupFile: nil, summary: "two")]
        var rows = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(good)) as? [[String: Any]])
        rows.insert(["kind": "somethingNew", "path": "/z"], at: 1)
        let file = dir.appendingPathComponent("journal.json")
        try JSONSerialization.data(withJSONObject: rows).write(to: file)
        let journal = MusicChangeJournal(directory: dir)
        #expect(Set(journal.all.map(\.summary)) == ["one", "two"])
        #expect(FileManager.default.fileExists(atPath: file.appendingPathExtension("unreadable").path))
    }

    @Test func aListThatIsNotAnArrayGivesNothing() {
        #expect(LocalLossyDecoding.list(LocalFolderRecord.self, from: Data("{\"a\":1}".utf8)) == nil)
        #expect(LocalLibraryIndex.recovering(from: Data("[1,2]".utf8)) == nil)
    }

    @Test func aFolderListThatIsNotAnArrayIsKeptBeforeTheNextSaveReplacesIt() async throws {
        let dir = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("folders.json")
        try Data("{\"truncated\":".utf8).write(to: file)
        let store = LocalLibraryStore(directory: dir)
        await store.forgetIndex()      // loads first, then saves the (empty) list over the file
        let kept = try String(contentsOf: file.appendingPathExtension("unreadable"), encoding: .utf8)
        #expect(kept == "{\"truncated\":")
    }

    @Test func aSecondProblemKeepsTheFirstCopyToo() throws {
        let dir = temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("x.json")
        for n in 1...4 {
            try Data("version \(n)".utf8).write(to: file)
            #expect(LocalLossyDecoding.keepAside(file))
        }
        func text(_ ext: String) -> String? { try? String(contentsOf: URL(fileURLWithPath: file.path + ext), encoding: .utf8) }
        #expect(text(".unreadable") == "version 4" && text(".unreadable.1") == "version 3" && text(".unreadable.2") == "version 2")
        #expect(!FileManager.default.fileExists(atPath: file.path + ".unreadable.3"))
    }
}
