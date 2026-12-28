import Foundation
import Testing
@testable import Laydio

extension DisplayLanguageGroup {
/// Your Library draws large lists, so what a change touches matters as much as what it shows. These hold the rules the Library's redraw fixes rest on:
/// download progress moves only its meter, never the list; the kept arrays (liked songs, finished downloads) are one storage until their list really
/// changes, so a view holding them as a play queue is seen as unchanged at once; the playlist-membership index follows every playlist change; and the
/// iPhone wording speaks of this device in every language table.
@Suite("Library update isolation")
@MainActor
struct LibraryUpdateIsolationTests {
    private func tempDir(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
    }

    private func song(_ i: Int, podcast: Bool = false) -> MusicTrack {
        var t = MusicTrack(id: "s\(i)", providerID: "p", title: "Song \(i)", durationMs: Int64(180_000 + i), artists: [MusicArtistRef(id: "", name: "Artist \(i % 7)")])
        if podcast { t.isPodcast = true }
        return t
    }

    /// The storage an array uses: equal for two arrays that share their storage (the case SwiftUI settles without looking at the songs).
    private func storage(_ a: [MusicTrack]) -> UnsafeRawPointer? { a.withUnsafeBufferPointer { $0.baseAddress.map(UnsafeRawPointer.init) } }

    /// A finished download as the app leaves it on disk: the audio file and its sidecar.
    private struct Sidecar: Codable { var track: MusicTrack; var fileName: String; var bytes: Int64; var savedAt: Date }
    private func saveFinished(_ t: MusicTrack, in dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "\(t.id).m4a"
        try Data([0, 1, 2, 3]).write(to: dir.appendingPathComponent(name))
        try JSONEncoder().encode(Sidecar(track: t, fileName: name, bytes: 4, savedAt: Date())).write(to: dir.appendingPathComponent(name + ".track.json"))
    }

    private func downloads(in dir: URL) -> MusicDownloads {
        MusicDownloads(resolver: MusicStreamResolver(registry: MusicRegistry(defaults: TestDefaults.make("dl.\(UUID().uuidString)")!)), directory: dir)
    }

    // MARK: downloads

    @Test func progressMovesTheMeterNeverTheList() throws {
        let dir = tempDir("dl-progress"); defer { try? FileManager.default.removeItem(at: dir) }
        let d = downloads(in: dir)
        let before = d.itemsRevision
        for i in 1...60 { d.tickForTesting("probe", written: Int64(i) * 1000, fraction: Double(i) / 60) }
        #expect(d.itemsRevision == before, "sixty progress updates must not touch the list every Library row reads")
        #expect(d.meter(for: "probe").fraction == 1)
        #expect(d.meter(for: "probe").bytes == 60_000)
    }

    @Test func finishedDownloadsAreOneArrayUntilTheListChanges() throws {
        let dir = tempDir("dl-done"); defer { try? FileManager.default.removeItem(at: dir) }
        let a = song(1), b = song(2)
        try saveFinished(a, in: dir); try saveFinished(b, in: dir)
        let d = downloads(in: dir)
        let first = d.doneTracks, again = d.doneTracks
        #expect(first.map(\.uid) == [a.uid, b.uid])
        #expect(storage(first) == storage(again), "two reads with no change between them hand out the same storage")
        for i in 1...10 { d.tickForTesting(a.uid, written: Int64(i), fraction: 0.5) }
        #expect(storage(d.doneTracks) == storage(first), "progress is not a change of the list")
        d.remove(a.uid)
        #expect(d.doneTracks.map(\.uid) == [b.uid], "a removal is seen at once")
        #expect(d.isSaved(b.uid) && !d.isSaved(a.uid))
    }

    // MARK: likes

    @Test func likedSongsAreOneArrayUntilTheLikesChange() {
        let dir = tempDir("liked-songs"); defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        let a = song(1), b = song(2), episode = song(3, podcast: true)
        lib.toggleLike(a); lib.toggleLike(episode); lib.toggleLike(b)
        let first = lib.likedSongs
        #expect(Set(first.map(\.uid)) == [a.uid, b.uid], "podcast episodes are not songs")
        #expect(storage(lib.likedSongs) == storage(first))
        lib.toggleLike(a)
        #expect(lib.likedSongs.map(\.uid) == [b.uid], "an un-like is seen at once")
        #expect(lib.likedSongs.map(\.uid) == lib.liked.filter { $0.isPodcast != true }.map(\.uid), "the kept array always equals a fresh filter")
    }

    @Test func aPlayAtTheHistoryCapChangesTheHistoryOnce() {
        let dir = tempDir("history-cap"); defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        lib.historyCap = 5
        for i in 1...5 { lib.recordPlay(song(i), playedMs: 1000) }
        let before = lib.historyRevision
        lib.recordPlay(song(6), playedMs: 1000)
        #expect(lib.historyRevision == before + 1, "the insert and the trim are one change")
        #expect(lib.history.count == 5 && lib.history.first?.track.uid == song(6).uid && !lib.history.contains { $0.track.uid == song(1).uid })
    }

    // MARK: playlist membership

    @Test func membershipFollowsEveryPlaylistChange() {
        let dir = tempDir("membership"); defer { try? FileManager.default.removeItem(at: dir) }
        let lib = MusicLibrary(directory: dir, debounce: .milliseconds(1))
        let cache = MusicMembershipCache.shared
        let t = song(1)
        #expect(cache.names(for: t.uid, in: lib).isEmpty)
        let p = lib.createPlaylist(name: "Road", tracks: [t])
        #expect(cache.names(for: t.uid, in: lib) == ["Road"], "creating a playlist with the song")
        lib.rename(p.id, to: "Night Drive")
        #expect(cache.names(for: t.uid, in: lib) == ["Night Drive"], "renaming")
        let q = lib.createPlaylist(name: "Gym")
        #expect(lib.add([t], to: q.id) == 1)
        #expect(Set(cache.names(for: t.uid, in: lib)) == ["Night Drive", "Gym"], "adding to another playlist")
        if let i = lib.playlist(id: q.id)?.tracks.firstIndex(where: { $0.uid == t.uid }) { lib.remove(at: IndexSet(integer: i), from: q.id) }
        #expect(cache.names(for: t.uid, in: lib) == ["Night Drive"], "removing it again")
        lib.delete(p.id)
        #expect(cache.names(for: t.uid, in: lib).isEmpty, "deleting the playlist")
    }

    @Test func membershipOfOneLibraryNeverAnswersForAnother() {
        let d1 = tempDir("m1"), d2 = tempDir("m2")
        defer { try? FileManager.default.removeItem(at: d1); try? FileManager.default.removeItem(at: d2) }
        let one = MusicLibrary(directory: d1, debounce: .milliseconds(1)), two = MusicLibrary(directory: d2, debounce: .milliseconds(1))
        let t = song(1)
        _ = one.createPlaylist(name: "Mine", tracks: [t])
        #expect(MusicMembershipCache.shared.names(for: t.uid, in: one) == ["Mine"])
        #expect(MusicMembershipCache.shared.names(for: t.uid, in: two).isEmpty, "two libraries at the same revision are still two")
    }

    // MARK: list cache keys

    @Test func aRevisionKeysTheListWithoutReadingTheSongs() {
        let list = (0..<6000).map { song($0) }
        let k1 = MusicTrackListCache.key(tracks: list, filter: "", ordering: MusicTrackOrdering(), presorted: true, revision: 7)
        let k2 = MusicTrackListCache.key(tracks: list, filter: "", ordering: MusicTrackOrdering(), presorted: true, revision: 8)
        #expect(k1 != k2, "a new revision is a new list")
        #expect(k1 == MusicTrackListCache.key(tracks: list, filter: "", ordering: MusicTrackOrdering(), presorted: true, revision: 7))
        #expect(k1 != MusicTrackListCache.key(tracks: list, filter: "x", ordering: MusicTrackOrdering(), presorted: true, revision: 7), "the filter is part of the key")
        let cache = MusicTrackListCache()
        let a = cache.snapshot(tracks: list, filter: "", ordering: MusicTrackOrdering(), presorted: true, revision: 7)
        let b = cache.snapshot(tracks: list, filter: "", ordering: MusicTrackOrdering(), presorted: true, revision: 7)
        #expect(storage(a.list) == storage(b.list), "the same revision hands rows the same queue storage")
    }

    // MARK: the text a row builds

    /// The kept lookups answer exactly what a fresh lookup would, in every language, and follow a change of language at once.
    @Test func keptWordingFollowsTheLanguage() {
        let saved = Localized.language.value; defer { Localized.language.value = saved }
        func fresh(_ key: String, _ code: String) -> String {
            let table = (code == "hi" || code == "te") ? Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) : nil
            let format = table?.localizedString(forKey: key, value: key, table: nil) ?? key
            #if os(iOS)
            return Localized.onDevice(format)
            #else
            return format
            #endif
        }
        let keys = ["Plays this song", "Like", "Unlike", "Downloaded", "Saved on this Mac."]
        for lang in [AppLanguage.hi, .en, .te, .hi, .en] {
            Localized.language.value = lang
            for k in keys {
                #expect(Localized.string(k) == fresh(k, lang.rawValue), "\(k) in \(lang.rawValue)")
                #expect(Localized.string(k) == Localized.string(k))
            }
            #expect(Localized.string("More actions for %@", "Song") == String(format: fresh("More actions for %@", lang.rawValue), "Song"))
        }
    }

    @Test func clockTextIsUnchanged() {
        let cases: [(Int64, String)] = [(0, "0:00"), (999, "0:00"), (5_000, "0:05"), (65_000, "1:05"), (600_000, "10:00"), (3_599_000, "59:59"),
                                        (3_600_000, "1:00:00"), (3_725_000, "1:02:05"), (36_005_000, "10:00:05"), (-4, "0:00")]
        for (ms, text) in cases { #expect(MusicTime.clock(ms: ms) == text, "\(ms) ms") }
        #expect(MusicTime.clock(.infinity) == "0:00")
        #expect(MusicTime.clock(.nan) == "0:00")
    }

    @Test func keptDisplayTitlesMatchAFreshCleaning() {
        let titles = ["Apudo Ipudo Video Song (4K) | Bommarillu Movie Songs | Siddharth, Genelia | Devi Sri Prasad", "Song [tCXGJQYZ9JA]", "Plain Title",
                      "Rathinamo - Official Music Video", "Song (Instrumental)"]
        for (i, title) in titles.enumerated() {
            let t = MusicTrack(id: "dt\(i)", providerID: "youtube", title: title, durationMs: 1, artists: [MusicArtistRef(id: "", name: "Singer")])
            let first = MusicDisplayTitle.display(for: t), again = MusicDisplayTitle.display(for: t)
            #expect(first == again)
            let id = MusicDisplayTitle.strippingVideoID(title)
            var expected = MusicDisplayTitle.clean(title: id.title, artists: ["Singer"]); expected.raw = title
            if id.stripped { expected.isNoisy = true }
            if MusicNativeNames.shared.title(for: t) == nil { #expect(first == (expected.isNoisy ? expected : nil), "\(title)") }
        }
        #expect(MusicNativeNames.isLatin("Hello") && !MusicNativeNames.isLatin("నమస్తే") && !MusicNativeNames.isLatin("123 !") && MusicNativeNames.isLatin("Café 2"))
    }

    // MARK: wording on iPhone and iPad

    @Test func theMacSentenceSpeaksOfThisDeviceInEveryTable() {
        #expect(Localized.onDevice("Saved on this Mac.") == "Saved on this device.")
        #expect(Localized.onDevice("इस Mac पर सहेजा गया") == "इस डिवाइस पर सहेजा गया")
        #expect(Localized.onDevice("इसी Mac पर") == "इसी डिवाइस पर")
        #expect(Localized.onDevice("आपके Mac में") == "आपके डिवाइस में")
        #expect(Localized.onDevice("ఈ Mac లో") == "ఈ పరికరం లో")
        #expect(Localized.onDevice("MacBook and macOS stay as they are") == "MacBook and macOS stay as they are", "only the phrase for this computer changes")
        #expect(Localized.onDevice("No change here") == "No change here")
    }
}
}
