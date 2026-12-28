import Testing
import Foundation
@testable import Laydio

/// A read that finishes after the person cancelled must not bring the import screen back.
@MainActor
struct ImportCancelTests {
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock(); private var open = false; private var waiting: CheckedContinuation<Void, Never>?
        func wait() async {
            await withCheckedContinuation { c in
                lock.lock()
                if open { lock.unlock(); c.resume() } else { waiting = c; lock.unlock() }
            }
        }
        func release() { lock.lock(); open = true; let c = waiting; waiting = nil; lock.unlock(); c?.resume() }
    }

    private func job(reader: @escaping SpotifyImportJob.Reader) -> (SpotifyImportJob, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("import-cancel-\(UUID().uuidString)", isDirectory: true)
        let defaults = TestDefaults.make("import-cancel.\(UUID().uuidString)")!
        let library = MusicLibrary(directory: dir.appendingPathComponent("lib"), debounce: .milliseconds(1))
        return (SpotifyImportJob(registry: MusicRegistry(defaults: defaults), library: library, directory: dir, defaults: defaults, reader: reader, sleeper: { _ in }), dir)
    }

    private let list = ImportList(kind: .playlist, name: "L", owner: nil, coverURL: nil, shareURL: nil,
                                  tracks: [ImportSourceTrack(spotifyID: "a", title: "A", artists: ["Ada"], album: nil, durationMs: 1000, explicit: nil)])

    @Test func aReadFinishingAfterCancelLeavesTheJobCancelled() async throws {
        let gate = Gate(), list = self.list
        let (job, dir) = job(reader: { _ in await gate.wait(); return list })
        defer { try? FileManager.default.removeItem(at: dir) }
        job.load(link: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M")
        #expect(job.phase == .reading)
        job.cancel()
        gate.release()
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(job.phase == .cancelled)
    }

    @Test func aReadFinishingAfterResetLeavesTheJobIdle() async throws {
        let gate = Gate(), list = self.list
        let (job, dir) = job(reader: { _ in await gate.wait(); return list })
        defer { try? FileManager.default.removeItem(at: dir) }
        job.load(link: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M")
        job.reset()
        gate.release()
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(job.phase == .idle)
    }
}
