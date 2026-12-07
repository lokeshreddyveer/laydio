import Foundation
import Testing
@testable import Laydio

/// Library work behind each screen at 1,000, 10,000 and 100,000 songs (three plays per song), reported as median / P95 / worst of repeated runs.
/// Opt-in (`LAYDIO_SCALE=1`): it is a measurement, run on an optimised build, not part of every regression pass.
@Suite("Library scale matrix", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYDIO_SCALE"] == "1"))
struct LibraryScaleMatrixTests {
    private func ms(_ block: () -> Void) -> Double {
        let d = ContinuousClock().measure(block)
        return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }

    private func stats(_ runs: [Double]) -> String {
        let s = runs.sorted()
        let p95 = s[min(s.count - 1, Int((Double(s.count) * 0.95).rounded(.up)) - 1)]
        return String(format: "median %.1f / P95 %.1f / worst %.1f ms", s[s.count / 2], p95, s.last ?? 0)
    }

    /// Restoring a backup: decode (off the main thread in the app) and merge (on it), into an empty library each run.
    @Test(arguments: [1_000, 10_000, 100_000]) @MainActor
    func importingABackupAtScale(songs n: Int) throws {
        let data = MusicLibraryFixture.data(songs: n, plays: n * 3)
        var decode: [Double] = [], merge: [Double] = []
        for _ in 0..<(n >= 100_000 ? 3 : 5) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("scale-import-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }
            let lib = MusicLibrary(directory: dir, debounce: .milliseconds(50))
            var file: MusicLibraryImport?
            decode.append(ms { file = try? MusicLibraryImport.decode(data) })
            var summary = MusicImportSummary()
            merge.append(ms { summary = lib.importBackup(file!) })
            #expect(summary.likedAdded == n && lib.liked.count == n)
            #expect(lib.addedAt(.song, lib.liked[n - 1].uid) != nil, "every imported song is recorded as added")
        }
        print("SCALE \(n) songs | import decode (background): \(stats(decode))")
        print("SCALE \(n) songs | import merge (main): \(stats(merge))")
    }

    @Test(arguments: [1_000, 10_000, 100_000])
    func libraryWorkAtScale(songs n: Int) {
        let b = MusicLibraryFixture.backup(songs: n, plays: n * 3)
        let repeats = n >= 100_000 ? 5 : 9
        let member = MusicLibraryStats.Membership(favorites: Set(b.liked.map(\.uid)), downloaded: [], imported: [])
        var work: [String: [Double]] = [:]
        var rowsCount = 0, hits = 0
        for _ in 0..<repeats {
            work["stats", default: []].append(ms { _ = MusicLibraryStats.artists(songs: b.liked, member: member, plays: b.history, savedAlbums: b.savedAlbums); _ = MusicLibraryStats.albums(songs: b.liked, member: member, plays: b.history) })
            work["derive artists", default: []].append(ms { _ = MusicLibraryDerived.artists(followed: b.followedArtists, songs: b.liked) })
            work["song rows", default: []].append(ms { rowsCount = MusicSongRows.rows(b.liked, added: { _ in nil }, last: MusicLibraryEngine.lastPlayed(b.history), counts: MusicLibraryEngine.playCounts(b.history), downloads: [:], imported: []).count })
            let counts = MusicLibraryEngine.playCounts(b.history)
            work["sort title", default: []].append(ms { _ = MusicLibraryOrdering.sorted(b.liked, by: .title) })
            work["sort most played", default: []].append(ms { _ = MusicLibraryOrdering.sorted(b.liked, by: .mostPlayed, playCounts: counts) })
            work["filter (typing)", default: []].append(ms { hits = MusicLibraryOrdering.filter(b.liked, query: "song 1").count })
            work["instant search", default: []].append(ms { _ = MusicLibraryOrdering.localSearch(b.liked, query: "song 12", title: \.title, text: { $0.title + " " + $0.artistLine }) })
            work["recently played", default: []].append(ms {
                let plays = MusicRecentPlays.filtered(b.history, period: .last90, query: "", now: Date())
                _ = MusicRecentPlays.groups(dates: MusicRecentPlays.timeline(plays, order: .newest).map(\.at), now: Date())
            })
            work["language ranking", default: []].append(ms { _ = MusicUserLanguages.ranking(from: b.liked) })
        }
        for (k, v) in work.sorted(by: { $0.key < $1.key }) { print("SCALE \(n) songs | \(k): \(stats(v))") }
        #expect(rowsCount == n)
        #expect(hits > 0)
    }
}
