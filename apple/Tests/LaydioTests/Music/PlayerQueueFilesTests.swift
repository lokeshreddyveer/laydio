import Foundation
import Testing
@testable import Laydio

@Suite("The player's saved queue", .serialized)
@MainActor
struct PlayerQueueFilesTests {
    private func rig() -> (dir: URL, library: MusicLibrary, resolver: MusicStreamResolver) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pq-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lib = MusicLibrary(directory: dir.appendingPathComponent("lib"), debounce: .milliseconds(1))
        let resolver = MusicStreamResolver(registry: MusicRegistry(defaults: TestDefaults.make("pq.\(UUID().uuidString)")!))
        return (dir, lib, resolver)
    }
    private func song(_ n: Int) -> MusicTrack {
        MusicTrack(id: "q\(n)", providerID: "p", title: "Song \(n)", durationMs: 200_000, artists: [MusicArtistRef(id: "", name: "Singer")])
    }

    @Test func theLatestEditsComeBackAfterARestart() {
        let r = rig(); defer { try? FileManager.default.removeItem(at: r.dir) }
        let state = r.dir.appendingPathComponent("state")
        let first = MusicPlayer(resolver: r.resolver, library: r.library, stateDirectory: state)
        first.enqueue([song(1), song(2)], quiet: true)
        first.saveAndWait()
        first.enqueue([song(3)], quiet: true)
        first.saveAndWait()
        let titles = first.queue.map(\.title)
        #expect(titles.count == 3)
        let second = MusicPlayer(resolver: r.resolver, library: r.library, stateDirectory: state)
        #expect(second.queue.map(\.title) == titles, "the second save is the one that is restored")
    }

    @Test func aDamagedQueueFileStartsAnEmptyQueue() throws {
        let r = rig(); defer { try? FileManager.default.removeItem(at: r.dir) }
        let state = r.dir.appendingPathComponent("state")
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: state.appendingPathComponent("queue.json"))
        let p = MusicPlayer(resolver: r.resolver, library: r.library, stateDirectory: state)
        #expect(p.queue.isEmpty)
    }
}
