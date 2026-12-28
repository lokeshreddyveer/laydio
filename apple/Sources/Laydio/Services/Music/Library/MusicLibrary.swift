import Foundation
import Observation

// The person's own music data: likes, playlists, history, follows, saved albums, blacklist and settings.
// Everything stays on this device. Each collection lives in its own JSON file and settings live in a separate file,
// so wiping or restoring one never touches the other.

enum MusicPlaylistSort: Sendable { case manual, name, newest, oldest, size }

/// A backup file read and decoded away from the main thread, ready to be merged into the library (`MusicLibrary.importBackup`).
struct MusicLibraryImport: Sendable {
    fileprivate let backup: MusicLibraryBackup

    /// Reads and decodes the file off the main thread: a large backup (100,000 songs, 300,000 plays) takes seconds to decode, and the screen must keep moving.
    static func read(_ url: URL) async throws -> MusicLibraryImport {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try decode(try Data(contentsOf: url))
        }.value
    }

    static func decode(_ data: Data) throws -> MusicLibraryImport {
        MusicLibraryImport(backup: try MusicJSONCoding.makeDecoder().decode(MusicLibraryBackup.self, from: data))
    }
}

struct MusicImportSummary: Equatable, Sendable {
    var likedAdded = 0, playlistsAdded = 0, playlistTracksAdded = 0, historyAdded = 0
    var artistsAdded = 0, albumsAdded = 0, blacklistAdded = 0
}

/// The backup file shape. It leaves out settings on purpose: those hold device specific data such as folder bookmarks.
private struct MusicLibraryBackup: Codable, Sendable {
    var schemaVersion: Int = 1
    var exportedAt: Date = Date()
    var liked: [MusicTrack] = []
    var playlists: [LocalPlaylist] = []
    var history: [PlayRecord] = []
    var followedArtists: [MusicArtist] = []
    var savedAlbums: [MusicAlbum] = []
    var blacklist: [String] = []

    init() {}
    private enum CodingKeys: String, CodingKey { case schemaVersion, exportedAt, liked, playlists, history, followedArtists, savedAlbums, blacklist }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        liked = try c.decodeIfPresent([MusicTrack].self, forKey: .liked) ?? []
        playlists = try c.decodeIfPresent([LocalPlaylist].self, forKey: .playlists) ?? []
        history = try c.decodeIfPresent([PlayRecord].self, forKey: .history) ?? []
        followedArtists = try c.decodeIfPresent([MusicArtist].self, forKey: .followedArtists) ?? []
        savedAlbums = try c.decodeIfPresent([MusicAlbum].self, forKey: .savedAlbums) ?? []
        blacklist = try c.decodeIfPresent([String].self, forKey: .blacklist) ?? []
    }
}

@MainActor @Observable
final class MusicLibrary {
    /// Stats need the whole listening history, so the list is allowed to grow far past the old cap.
    static let historyLimit = 50_000
    /// How many plays are kept. Only a test changes it.
    @ObservationIgnored var historyCap = MusicLibrary.historyLimit
    static let recentLimit = 50

    var settings: MusicSettings { didSet { if settings != oldValue { settingsStore.save(settings) } } }
    /// Goes up by one on every change of the collection next to it. An observed array only says that it changed, not whether; a screen asks these instead of
    /// comparing counts, ends or names (and so also sees a reorder in the middle, which count-and-ends cannot).
    private(set) var likedRevision = 0
    private(set) var playlistsRevision = 0
    private(set) var historyRevision = 0
    /// True for the app's own library: its history sets the long-term part of `MusicUserLanguages` (a test's library never does).
    @ObservationIgnored var leadsLanguageHistory = false {
        didSet { if leadsLanguageHistory { MusicUserLanguages.refresh(from: history.map(\.track)) } }
    }
    private(set) var followedRevision = 0
    private(set) var albumsRevision = 0
    private(set) var additionsRevision = 0
    private(set) var pinsRevision = 0

    private(set) var liked: [MusicTrack] { didSet { likedStore.save(liked); likedRevision &+= 1 } }
    private(set) var playlists: [LocalPlaylist] { didSet { playlistsStore.save(playlists); playlistsRevision &+= 1 } }
    private(set) var history: [PlayRecord] { didSet { historyStore.save(history); historyRevision &+= 1; if leadsLanguageHistory { MusicUserLanguages.refresh(from: history.prefix(MusicUserLanguages.historyWindow).map(\.track)) } } }
    private(set) var followedArtists: [MusicArtist] { didSet { artistsStore.save(followedArtists); followedRevision &+= 1 } }
    private(set) var savedAlbums: [MusicAlbum] { didSet { albumsStore.save(savedAlbums); albumsRevision &+= 1 } }
    private(set) var blacklist: Set<String> { didSet { blacklistStore.save(blacklist.sorted()); blacklistRevision &+= 1 } }
    private(set) var blacklistRevision = 0
    /// When each like, follow and saved album happened ("kind|key" to the time), kept from now on. Older items have no date; none is invented for them.
    private(set) var additions: [String: Date] { didSet { additionsStore.save(additions); additionsRevision &+= 1 } }

    /// What the person pinned to the top of Your Library, in their own order ("kind|key"). Pinning is its own list: it never likes, follows, saves or downloads anything.
    private(set) var pins: [String] { didSet { pinsStore.save(pins); pinsRevision &+= 1 } }
    /// Names this library apart from any other (caches keyed by its revisions must not mistake a new library at a reused address for an old one).
    @ObservationIgnored let instanceID = UUID()
    @ObservationIgnored private let pinsStore: MusicJSONStore<[String]>
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let settingsStore: MusicJSONStore<MusicSettings>
    @ObservationIgnored private let likedStore: MusicJSONStore<[MusicTrack]>
    @ObservationIgnored private let playlistsStore: MusicJSONStore<[LocalPlaylist]>
    @ObservationIgnored private let historyStore: MusicJSONStore<[PlayRecord]>
    @ObservationIgnored private let artistsStore: MusicJSONStore<[MusicArtist]>
    @ObservationIgnored private let albumsStore: MusicJSONStore<[MusicAlbum]>
    @ObservationIgnored private let blacklistStore: MusicJSONStore<[String]>
    @ObservationIgnored private let additionsStore: MusicJSONStore<[String: Date]>
    @ObservationIgnored private let resumeStore: MusicJSONStore<[String: MusicResumePoint]>
    /// Where each long recording was left (song uid to place), so it carries on from there. Kept per recording and pruned by age and count.
    @ObservationIgnored private var resumePoints: [String: MusicResumePoint] { didSet { resumeStore.save(resumePoints) } }
    /// The person's folders for playlists (a separate file, so a library saved before folders existed loads unchanged).
    @ObservationIgnored lazy var playlistFolders = MusicPlaylistFolderBook(directory: directory)
    /// The person's rule-based smart playlists (their own file; only the rules are stored, the songs are worked out when the list is opened).
    @ObservationIgnored lazy var smartRules = MusicSmartRuleBook(directory: directory)

    init(directory: URL, debounce: Duration = .seconds(1)) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func file(_ n: String) -> URL { directory.appendingPathComponent(n + ".json") }
        let settingsStore = MusicJSONStore<MusicSettings>(url: file("settings"), debounce: debounce)
        let likedStore = MusicJSONStore<[MusicTrack]>(url: file("liked"), debounce: debounce)
        let playlistsStore = MusicJSONStore<[LocalPlaylist]>(url: file("playlists"), debounce: debounce)
        let historyStore = MusicJSONStore<[PlayRecord]>(url: file("history"), debounce: debounce)
        let artistsStore = MusicJSONStore<[MusicArtist]>(url: file("artists"), debounce: debounce)
        let albumsStore = MusicJSONStore<[MusicAlbum]>(url: file("albums"), debounce: debounce)
        let blacklistStore = MusicJSONStore<[String]>(url: file("blacklist"), debounce: debounce)
        let additionsStore = MusicJSONStore<[String: Date]>(url: file("additions"), debounce: debounce)
        let resumeStore = MusicJSONStore<[String: MusicResumePoint]>(url: file("resume"), debounce: debounce)
        let pinsStore = MusicJSONStore<[String]>(url: file("pins"), debounce: debounce)
        self.pinsStore = pinsStore
        self.settingsStore = settingsStore; self.likedStore = likedStore; self.playlistsStore = playlistsStore
        self.historyStore = historyStore; self.artistsStore = artistsStore; self.albumsStore = albumsStore
        self.blacklistStore = blacklistStore; self.additionsStore = additionsStore; self.resumeStore = resumeStore

        settings = settingsStore.load() ?? MusicSettings()
        liked = Self.dedupe(likedStore.load() ?? [], key: \.uid)
        playlists = Self.cleanPlaylists(playlistsStore.load() ?? [])
        let hist = (historyStore.load() ?? []).sorted { $0.at > $1.at }
        history = Array(hist.prefix(Self.historyLimit))
        followedArtists = Self.dedupe(artistsStore.load() ?? [], key: \.uid)
        savedAlbums = Self.dedupe(albumsStore.load() ?? [], key: \.uid)
        blacklist = Set(blacklistStore.load() ?? [])
        additions = additionsStore.load() ?? [:]
        pins = Self.dedupe(pinsStore.load() ?? [], key: { $0 })
        resumePoints = MusicResumeRules.pruned(resumeStore.load() ?? [:])
    }

    // MARK: Helpers

    /// Keeps the first item for each key, so the original order is stable.
    static func dedupe<T>(_ items: [T], key: (T) -> String) -> [T] {
        var seen = Set<String>()
        return items.filter { seen.insert(key($0)).inserted }
    }

    private static func cleanPlaylists(_ list: [LocalPlaylist]) -> [LocalPlaylist] {
        var seenIDs = Set<UUID>()
        return list.compactMap { p in
            guard seenIDs.insert(p.id).inserted else { return nil }
            var p = p
            p.tracks = dedupe(p.tracks, key: \.uid)
            return p
        }
    }

    private static func cleanName(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "Untitled playlist" : t
    }

    /// Same behaviour as the list `onMove` in SwiftUI, without needing SwiftUI.
    private static func moved<T>(_ items: [T], from source: IndexSet, to destination: Int) -> [T] {
        let valid = source.filter { items.indices.contains($0) }
        guard !valid.isEmpty else { return items }
        let moving = valid.map { items[$0] }
        var rest = items
        for i in valid.reversed() { rest.remove(at: i) }
        let shift = valid.filter { $0 < destination }.count
        let target = min(max(destination - shift, 0), rest.count)
        rest.insert(contentsOf: moving, at: target)
        return rest
    }

    // MARK: Resume points

    /// Where to carry on this recording, or nil when it should start from the beginning.
    func resumePosition(for t: MusicTrack, duration: Double, minMinutes: Int = MusicSeekPrefs.resumeMinutes()) -> Double? {
        MusicResumeRules.resumeAt(resumePoints[t.uid], duration: duration, minMinutes: minMinutes)
    }
    func rememberResume(_ t: MusicTrack, position: Double, duration: Double, minMinutes: Int = MusicSeekPrefs.resumeMinutes()) {
        guard MusicResumeRules.shouldRemember(position: position, duration: duration, minMinutes: minMinutes) else { return }
        resumePoints[t.uid] = MusicResumePoint(position: position, duration: duration, savedAt: Date())
    }
    func forgetResume(_ t: MusicTrack) { if resumePoints[t.uid] != nil { resumePoints[t.uid] = nil } }

    // MARK: Likes

    /// A liked song is liked wherever the same recording appears: a copy from another source (a chart row, a catalogue copy) is the same favourite when the recording is the same (same title, artists, version and length,
    /// or the same recording code). Another version (a remix, a live take) is not: it stays its own song.
    /// Whether the song is liked: its own id, or another source's copy of the same recording. One set lookup and one dictionary read, both rebuilt only when the
    /// likes change (a row used to scan every liked song each time it was drawn). Reading `likedRevision` keeps the caller following every change of the likes.
    func isLiked(_ t: MusicTrack) -> Bool {
        if likedIDs?.revision != likedRevision { likedIDs = (likedRevision, Set(liked.map(\.uid))) }
        return likedIDs?.uids.contains(t.uid) == true || !equivalentLiked(to: t).isEmpty
    }
    @ObservationIgnored private var likedIDs: (revision: Int, uids: Set<String>)?

    @ObservationIgnored private var likedIndex: (revision: Int, byTitle: [String: [MusicTrack]])?

    /// The liked songs without podcast episodes. One array, kept until the likes change: views that hold it (a shelf's play queue) are handed the same
    /// storage on every pass, so SwiftUI sees "unchanged" at once instead of comparing thousands of songs one by one (a freshly filtered copy was compared
    /// in full on every update of the Library overview). Reading it follows `likedRevision`.
    var likedSongs: [MusicTrack] {
        if likedSongsMemo?.revision != likedRevision { likedSongsMemo = (likedRevision, liked.filter { $0.isPodcast != true }) }
        return likedSongsMemo?.list ?? []
    }
    @ObservationIgnored private var likedSongsMemo: (revision: Int, list: [MusicTrack])?

    /// The liked songs that are this recording under another source's id, found by the song's title key (one dictionary read, rebuilt only when the likes change).
    private func equivalentLiked(to t: MusicTrack) -> [MusicTrack] {
        if likedIndex?.revision != likedRevision {
            likedIndex = (likedRevision, Dictionary(grouping: liked, by: { MusicSongIdentity.titleKey($0.title, artists: $0.artists.map(\.name)) }))
        }
        let key = MusicSongIdentity.titleKey(t.title, artists: t.artists.map(\.name))
        return (likedIndex?.byTitle[key] ?? []).filter { $0.uid != t.uid && MusicSongIdentity.sameSong($0, t) }
    }

    /// When something was added, if the time was kept.
    func addedAt(_ kind: MusicAdditionKind, _ key: String) -> Date? { additions[MusicRecentlyAdded.storageKey(kind, key)] }
    private func noteAdded(_ kind: MusicAdditionKind, _ key: String) { additions[MusicRecentlyAdded.storageKey(kind, key)] = Date() }
    private func noteAdded(_ kind: MusicAdditionKind, _ keys: [String]) {
        guard !keys.isEmpty else { return }
        let now = Date()
        var next = additions
        for k in keys { next[MusicRecentlyAdded.storageKey(kind, k)] = now }
        additions = next
    }
    private func noteRemoved(_ kind: MusicAdditionKind, _ key: String) { additions[MusicRecentlyAdded.storageKey(kind, key)] = nil }

    func toggleLike(_ t: MusicTrack) {
        if isLiked(t) {
            // un-liking takes away every copy of this recording that was liked, so it does not stay liked under another source's id
            let gone = Set(liked.filter { $0.uid == t.uid }.map(\.uid) + equivalentLiked(to: t).map(\.uid))
            liked.removeAll { gone.contains($0.uid) }
            for uid in gone { noteRemoved(.song, uid) }
        } else { liked.insert(t, at: 0); noteAdded(.song, t.uid) }
        Task { await MusicRecommenderRuntime.shared.historyChanged() }
    }

    // MARK: Playlists

    func playlist(id: LocalPlaylist.ID) -> LocalPlaylist? { playlists.first { $0.id == id } }

    @discardableResult
    func createPlaylist(name: String, tracks: [MusicTrack] = []) -> LocalPlaylist {
        let p = LocalPlaylist(name: Self.cleanName(name), tracks: Self.dedupe(tracks, key: \.uid))
        playlists.append(p)
        return p
    }

    func rename(_ id: LocalPlaylist.ID, to name: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].name = Self.cleanName(name)
    }
    func rename(_ p: LocalPlaylist, to name: String) { rename(p.id, to: name) }

    func delete(_ id: LocalPlaylist.ID) { playlists.removeAll { $0.id == id } }
    func delete(_ p: LocalPlaylist) { delete(p.id) }

    /// Adds tracks the playlist does not already hold. Returns how many were added.
    @discardableResult
    func add(_ tracks: [MusicTrack], to id: LocalPlaylist.ID) -> Int {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return 0 }
        var have = Set(playlists[i].tracks.map(\.uid))
        let fresh = tracks.filter { have.insert($0.uid).inserted }
        guard !fresh.isEmpty else { return 0 }
        playlists[i].tracks.append(contentsOf: fresh)
        return fresh.count
    }

    /// Puts a playlist's songs back exactly as they were (Undo of a removal or a reorder).
    func replaceTracks(_ tracks: [MusicTrack], in id: LocalPlaylist.ID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].tracks = tracks
    }

    func remove(at offsets: IndexSet, from id: LocalPlaylist.ID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        var tracks = playlists[i].tracks
        for o in offsets.sorted(by: >) where tracks.indices.contains(o) { tracks.remove(at: o) }
        playlists[i].tracks = tracks
    }

    func move(from source: IndexSet, to destination: Int, in id: LocalPlaylist.ID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].tracks = Self.moved(playlists[i].tracks, from: source, to: destination)
    }

    /// Reorders the playlists list itself (the manual order is the stored order).
    func movePlaylists(from source: IndexSet, to destination: Int) {
        playlists = Self.moved(playlists, from: source, to: destination)
    }

    func sortedPlaylists(_ sort: MusicPlaylistSort) -> [LocalPlaylist] {
        switch sort {
        case .manual: return playlists
        case .name: return playlists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .newest: return playlists.sorted { $0.created > $1.created }
        case .oldest: return playlists.sorted { $0.created < $1.created }
        case .size: return playlists.sorted { $0.tracks.count > $1.tracks.count }
        }
    }

    // MARK: History

    func recordPlay(_ t: MusicTrack, playedMs: Int64) {
        // One assignment, so the store is saved and the languages are worked out once per play (not once for the insert and again for the trim).
        var plays = history
        plays.insert(PlayRecord(track: t, at: Date(), playedMs: max(0, playedMs)), at: 0)
        if plays.count > historyCap { plays.removeLast(plays.count - historyCap) }
        history = plays
    }

    /// Takes the given plays out of the history (each matched by its recording and its moment). Nothing else is touched: a saved song, a favorite, a download, a playlist entry or an album stays.
    func removeHistory(_ plays: [PlayRecord]) {
        guard !plays.isEmpty else { return }
        let gone = Set(plays.map { Self.playKey($0) })
        history.removeAll { gone.contains(Self.playKey($0)) }
    }
    /// Forgets the whole listening history. Saved songs, favorites, downloads, playlists and albums are not touched.
    // MARK: pins

    func isPinned(_ kind: MusicAdditionKind, _ key: String) -> Bool { pins.contains(MusicLibraryPins.key(kind, key)) }
    func togglePin(_ kind: MusicAdditionKind, _ key: String) {
        let k = MusicLibraryPins.key(kind, key)
        if let i = pins.firstIndex(of: k) { pins.remove(at: i) } else { pins.append(k) }
    }
    func movePins(from source: IndexSet, to destination: Int) { pins = Self.moved(pins, from: source, to: destination) }
    func unpin(_ key: String) { pins.removeAll { $0 == key } }

    func clearHistory() { if !history.isEmpty { history = [] } }
    private static func playKey(_ r: PlayRecord) -> String { r.track.uid + "|" + String(r.at.timeIntervalSince1970) }

    /// The history in local day buckets (Today, Yesterday, weekdays, Last week, months). Row indices refer to the full history.
    func historyBuckets(filter: String = "", now: Date = Date(), calendar: Calendar = .current) -> [MusicHistoryBucket] {
        MusicHistoryBuckets.filtered(MusicHistoryBuckets.buckets(history, now: now, calendar: calendar), query: filter)
    }

    /// Unique tracks, newest first.
    var recent: [MusicTrack] {
        var seen = Set<String>()
        var out: [MusicTrack] = []
        for r in history where seen.insert(r.track.uid).inserted {
            out.append(r.track)
            if out.count == Self.recentLimit { break }
        }
        return out
    }

    /// Most played first; ties go to the more recently played track.
    /// Home asks for the top tracks on every redraw and the history can hold 50,000 rows: the ranking is kept until the history changes.
    @ObservationIgnored private var topMemo: (count: Int, first: Date?, tracks: [MusicTrack])?
    private static let topMemoSize = 20

    func topTracks(limit: Int = 20) -> [MusicTrack] {
        guard limit > 0 else { return [] }
        if limit <= Self.topMemoSize, let m = topMemo, m.count == history.count, m.first == history.first?.at { return Array(m.tracks.prefix(limit)) }
        var counts: [String: (n: Int, track: MusicTrack, first: Int)] = [:]
        for (i, r) in history.enumerated() {
            if var e = counts[r.track.uid] { e.n += 1; counts[r.track.uid] = e } else { counts[r.track.uid] = (1, r.track, i) }
        }
        let ranked = counts.values.sorted { $0.n != $1.n ? $0.n > $1.n : $0.first < $1.first }
        let top = ranked.prefix(max(limit, Self.topMemoSize)).map(\.track)
        if limit <= Self.topMemoSize { topMemo = (history.count, history.first?.at, top) }
        return Array(top.prefix(limit))
    }

    // MARK: Follows, saved albums

    func isFollowing(_ a: MusicArtist) -> Bool { followedArtists.contains { $0.uid == a.uid } }
    func toggleFollow(_ a: MusicArtist) {
        if let i = followedArtists.firstIndex(where: { $0.uid == a.uid }) { followedArtists.remove(at: i); noteRemoved(.artist, a.uid) } else { followedArtists.insert(a, at: 0); noteAdded(.artist, a.uid) }
    }

    func isSaved(_ a: MusicAlbum) -> Bool { savedAlbums.contains { $0.uid == a.uid } }
    func toggleSave(_ a: MusicAlbum) {
        if let i = savedAlbums.firstIndex(where: { $0.uid == a.uid }) { savedAlbums.remove(at: i); noteRemoved(.album, a.uid) } else { savedAlbums.insert(a, at: 0); noteAdded(.album, a.uid) }
    }

    // MARK: Blacklist (track uid or artist id)

    // An empty id is nobody: a plain-text credit has none, and a blocked "" would match every such artist (and every local file). It is never stored, and one that an
    // earlier version stored is never matched.
    func isBlacklisted(_ t: MusicTrack) -> Bool { Self.isBlacklisted(t, in: blacklist) }
    /// The never-play rule on a captured list, for work done off the main actor: the song itself, or any of its artists with an id.
    nonisolated static func isBlacklisted(_ t: MusicTrack, in blacklist: Set<String>) -> Bool {
        blacklist.contains(t.uid) || t.artists.contains { !$0.id.isEmpty && blacklist.contains($0.id) }
    }
    func toggleBlacklist(_ t: MusicTrack) { toggleBlacklistKey(t.uid) }

    func isBlacklisted(artist: MusicArtistRef) -> Bool { !artist.id.isEmpty && blacklist.contains(artist.id) }
    func toggleBlacklist(artist: MusicArtistRef) { toggleBlacklistKey(artist.id) }

    private func toggleBlacklistKey(_ key: String) {
        guard !key.isEmpty else { return }
        if blacklist.contains(key) { blacklist.remove(key) } else { blacklist.insert(key) }
    }

    // MARK: Backup

    /// A readable JSON backup of the person's own library. Settings are not included.
    func exportJSON() -> Data {
        var b = MusicLibraryBackup()
        b.liked = liked; b.playlists = playlists; b.history = history
        b.followedArtists = followedArtists; b.savedAlbums = savedAlbums; b.blacklist = blacklist.sorted()
        let enc = MusicJSONCoding.makeEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return (try? enc.encode(b)) ?? Data()
    }

    /// Merges a backup into the library. Nothing already here is removed or replaced.
    @discardableResult
    func importJSON(_ data: Data) throws -> MusicImportSummary { importBackup(try MusicLibraryImport.decode(data)) }

    /// Merges a decoded backup. Each kind of addition is recorded in one change (one change per item copied the whole record each time: quadratic).
    func importBackup(_ file: MusicLibraryImport) -> MusicImportSummary {
        let b = file.backup
        var s = MusicImportSummary()

        let haveLiked = Set(liked.map(\.uid))
        let newLiked = Self.dedupe(b.liked, key: \.uid).filter { !haveLiked.contains($0.uid) }
        if !newLiked.isEmpty { liked.append(contentsOf: newLiked); s.likedAdded = newLiked.count; noteAdded(.song, newLiked.map(\.uid)) }

        for incoming in Self.cleanPlaylists(b.playlists) {
            if let i = playlists.firstIndex(where: { $0.id == incoming.id }) {
                s.playlistTracksAdded += add(incoming.tracks, to: playlists[i].id)
            } else {
                playlists.append(incoming)
                s.playlistsAdded += 1
                s.playlistTracksAdded += incoming.tracks.count
            }
        }

        var seen = Set(history.map { "\($0.track.uid)|\($0.at.timeIntervalSince1970.rounded())" })
        let newHistory = b.history.filter { seen.insert("\($0.track.uid)|\($0.at.timeIntervalSince1970.rounded())").inserted }
        if !newHistory.isEmpty {
            let merged = (history + newHistory).sorted { $0.at > $1.at }
            history = Array(merged.prefix(Self.historyLimit))
            s.historyAdded = newHistory.count
        }

        let haveArtists = Set(followedArtists.map(\.uid))
        let newArtists = Self.dedupe(b.followedArtists, key: \.uid).filter { !haveArtists.contains($0.uid) }
        if !newArtists.isEmpty { followedArtists.append(contentsOf: newArtists); s.artistsAdded = newArtists.count; noteAdded(.artist, newArtists.map(\.uid)) }

        let haveAlbums = Set(savedAlbums.map(\.uid))
        let newAlbums = Self.dedupe(b.savedAlbums, key: \.uid).filter { !haveAlbums.contains($0.uid) }
        if !newAlbums.isEmpty { savedAlbums.append(contentsOf: newAlbums); s.albumsAdded = newAlbums.count; noteAdded(.album, newAlbums.map(\.uid)) }

        let newBlocked = Set(b.blacklist).subtracting(blacklist)
        if !newBlocked.isEmpty { blacklist.formUnion(newBlocked); s.blacklistAdded = newBlocked.count }
        return s
    }

    // MARK: local files that moved

    /// A local file was renamed or moved: its id is a digest of its path, so the id changes with the path. Every place that held the old song (likes, playlists,
    /// history, the dates things were added, the place it was left at, the blocked list) follows it to the new one, so the person keeps what they had.
    /// `moves` maps the old song's uid to the same file as it is listed now.
    func followLocalFiles(_ moves: [String: MusicTrack]) {
        guard !moves.isEmpty else { return }
        if liked.contains(where: { moves[$0.uid] != nil }) { liked = Self.dedupe(liked.map { moves[$0.uid] ?? $0 }, key: \.uid) }
        if playlists.contains(where: { $0.tracks.contains { moves[$0.uid] != nil } }) {
            playlists = playlists.map { p in var p = p; p.tracks = Self.dedupe(p.tracks.map { moves[$0.uid] ?? $0 }, key: \.uid); return p }
        }
        if history.contains(where: { moves[$0.track.uid] != nil }) {
            history = history.map { r in var r = r; if let t = moves[r.track.uid] { r.track = t }; return r }
        }
        // Everything is taken out under its old id first and put back under its new one after: when one rename frees the name another takes, neither overwrites the other.
        var dates = additions
        var datesMoved: [String: Date] = [:], resumed: [String: MusicResumePoint] = [:], blocked: [String] = []
        for (old, new) in moves {
            for kind in [MusicAdditionKind.song, .local] {
                if let d = dates.removeValue(forKey: MusicRecentlyAdded.storageKey(kind, old)) { datesMoved[MusicRecentlyAdded.storageKey(kind, new.uid)] = d }
            }
            if let r = resumePoints.removeValue(forKey: old) { resumed[new.uid] = r }
            if blacklist.contains(old) { blacklist.remove(old); blocked.append(new.uid) }
        }
        for (to, d) in datesMoved { dates[to] = dates[to].map { max($0, d) } ?? d }   // the later date stays when the new id has its own
        for (uid, r) in resumed { resumePoints[uid] = r }
        blocked.forEach { blacklist.insert($0) }
        if !datesMoved.isEmpty { additions = dates }
    }

    /// Covers of the person's own servers that an earlier build saved with the login in the address are rewritten without it (likes, playlists, history).
    /// True when anything changed.
    @discardableResult
    func scrubSubsonicLogins(servers: [SubsonicServer]) -> Bool {
        guard !servers.isEmpty else { return false }
        var touched = 0
        func fix(_ t: MusicTrack) -> MusicTrack { guard let n = t.scrubbingSubsonicLogins(servers: servers) else { return t }; touched += 1; return n }
        let likedNow = liked.map(fix); if touched > 0 { liked = likedNow }
        var before = touched
        let listsNow = playlists.map { p -> LocalPlaylist in var p = p; p.tracks = p.tracks.map(fix); return p }; if touched > before { playlists = listsNow }
        before = touched
        let historyNow = history.map { r -> PlayRecord in var r = r; r.track = fix(r.track); return r }; if touched > before { history = historyNow }
        return touched > 0
    }

    /// Writes every list again as it is now. Lists load with any server login already cut out of their cover addresses (`MusicThumbnail`), so this is what takes the login off the files on disk.
    func rewriteStores() {
        liked = liked; playlists = playlists; history = history; savedAlbums = savedAlbums; followedArtists = followedArtists
    }

    // MARK: Persistence control

    /// Writes everything queued right now. Used before quitting and by tests.
    func flush() {
        settingsStore.flush(); likedStore.flush(); playlistsStore.flush(); historyStore.flush()
        artistsStore.flush(); albumsStore.flush(); pinsStore.flush(); blacklistStore.flush(); additionsStore.flush(); resumeStore.flush()
        playlistFolders.flush(); smartRules.flush()
    }

    /// Privacy wipe: deletes every file and empties memory. `keepSettings` leaves the settings file alone.
    func clearAll(keepSettings: Bool = false) {
        liked = []; playlists = []; history = []; followedArtists = []; savedAlbums = []; blacklist = []
        if !keepSettings { settings = MusicSettings() }
        likedStore.delete(); playlistsStore.delete(); historyStore.delete()
        artistsStore.delete(); albumsStore.delete(); blacklistStore.delete()
        pins = []; pinsStore.delete()
        additions = [:]; additionsStore.delete()   // the dates things were added go with them
        resumePoints = [:]; resumeStore.delete()   // where each song was left shows what was listened to
        playlistFolders.clear(); smartRules.clear()
        if !keepSettings { settingsStore.delete() }
    }
}

// MARK: Sync with the person's other devices

/// How each part of the library is read, and changed from another device's copy, by `MusicCloudSync`. Lives in this file because it sets the stored lists.
extension MusicLibrary {
    /// Plays older than this stay on the device that made them; the rest are kept the same everywhere.
    static let syncedHistoryDays = 120

    func syncKinds() -> [MusicSyncKind] {
        func enc<T: Encodable>(_ v: T) -> Data { (try? MusicJSONCoding.makeEncoder().encode(v)) ?? Data() }
        func dec<T: Decodable>(_ d: Data) -> T? { try? MusicJSONCoding.makeDecoder().decode(T.self, from: d) }
        func additionDate(_ kind: MusicAdditionKind, _ key: String) -> Date? { additions[MusicRecentlyAdded.storageKey(kind, key)] }
        func playKey(_ r: PlayRecord) -> String { r.track.uid + "|" + String(Int(r.at.timeIntervalSince1970)) }
        func playTime(_ key: String) -> Date? { key.split(separator: "|").last.flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) } }
        let cutoff: @MainActor () -> Date = { Date().addingTimeInterval(-Double(Self.syncedHistoryDays) * 86_400) }

        return [
            MusicSyncKind(name: "liked", revision: { [unowned self] in likedRevision },
                          read: { [unowned self] in Dictionary(liked.map { ($0.uid, enc($0)) }, uniquingKeysWith: { a, _ in a }) },
                          apply: { [unowned self] up, rm in
                              var list = liked.filter { !rm.contains($0.uid) }
                              for (k, d) in up { guard let t: MusicTrack = dec(d) else { continue }
                                  if let i = list.firstIndex(where: { $0.uid == k }) { list[i] = t } else { list.append(t) } }
                              if list != liked { liked = list }
                          }, addedAt: { [unowned self] k in additionDate(.song, k) }),
            MusicSyncKind(name: "playlists", revision: { [unowned self] in playlistsRevision },
                          read: { [unowned self] in Dictionary(playlists.map { ($0.id.uuidString, enc($0)) }, uniquingKeysWith: { a, _ in a }) },
                          apply: { [unowned self] up, rm in
                              var list = playlists.filter { !rm.contains($0.id.uuidString) }
                              for (k, d) in up { guard let p: LocalPlaylist = dec(d) else { continue }
                                  if let i = list.firstIndex(where: { $0.id.uuidString == k }) { list[i] = p } else { list.append(p) } }
                              list = Self.cleanPlaylists(list)
                              if list != playlists { playlists = list }
                          }, addedAt: { [unowned self] k in playlists.first { $0.id.uuidString == k }?.created }),
            MusicSyncKind(name: "history", revision: { [unowned self] in historyRevision },
                          read: { [unowned self] in
                              let from = cutoff()
                              return Dictionary(history.prefix { $0.at >= from }.map { (playKey($0), enc($0)) }, uniquingKeysWith: { a, _ in a })
                          },
                          apply: { [unowned self] up, rm in
                              var list = history.filter { !rm.contains(playKey($0)) }
                              let have = Set(list.map(playKey))
                              for (k, d) in up where !have.contains(k) { if let r: PlayRecord = dec(d) { list.append(r) } }
                              list.sort { $0.at > $1.at }
                              let capped = Array(list.prefix(Self.historyLimit))
                              if capped != history { history = capped }
                          }, addedAt: { playTime($0) },
                          retains: { k in (playTime(k) ?? .distantFuture) >= cutoff() }, minWriteInterval: 120),
            MusicSyncKind(name: "followed", revision: { [unowned self] in followedRevision },
                          read: { [unowned self] in Dictionary(followedArtists.map { ($0.uid, enc($0)) }, uniquingKeysWith: { a, _ in a }) },
                          apply: { [unowned self] up, rm in
                              var list = followedArtists.filter { !rm.contains($0.uid) }
                              for (k, d) in up { guard let a: MusicArtist = dec(d) else { continue }
                                  if let i = list.firstIndex(where: { $0.uid == k }) { list[i] = a } else { list.append(a) } }
                              if list != followedArtists { followedArtists = list }
                          }, addedAt: { [unowned self] k in additionDate(.artist, k) }),
            MusicSyncKind(name: "albums", revision: { [unowned self] in albumsRevision },
                          read: { [unowned self] in Dictionary(savedAlbums.map { ($0.uid, enc($0)) }, uniquingKeysWith: { a, _ in a }) },
                          apply: { [unowned self] up, rm in
                              var list = savedAlbums.filter { !rm.contains($0.uid) }
                              for (k, d) in up { guard let a: MusicAlbum = dec(d) else { continue }
                                  if let i = list.firstIndex(where: { $0.uid == k }) { list[i] = a } else { list.append(a) } }
                              if list != savedAlbums { savedAlbums = list }
                          }, addedAt: { [unowned self] k in additionDate(.album, k) }),
            MusicSyncKind(name: "blocked", revision: { [unowned self] in blacklistRevision },
                          read: { [unowned self] in Dictionary(blacklist.map { ($0, enc($0)) }, uniquingKeysWith: { a, _ in a }) },
                          apply: { [unowned self] up, rm in
                              var set = blacklist.subtracting(rm)
                              set.formUnion(up.keys)
                              if set != blacklist { blacklist = set }
                          }),
            // The pinned order is one value: whichever device changed it last decides the whole order.
            MusicSyncKind(name: "pins", revision: { [unowned self] in pinsRevision },
                          read: { [unowned self] in pins.isEmpty ? [:] : ["order": enc(pins)] },
                          apply: { [unowned self] up, rm in
                              if let d = up["order"], let list: [String] = dec(d) { if list != pins { pins = Self.dedupe(list, key: { $0 }) } }
                              else if rm.contains("order"), !pins.isEmpty { pins = [] }
                          }),
            // When each like, follow and save happened, so "recently added" reads the same on every device.
            MusicSyncKind(name: "additions", revision: { [unowned self] in additionsRevision },
                          read: { [unowned self] in Dictionary(additions.map { ($0.key, enc($0.value)) }, uniquingKeysWith: { a, _ in a }) },
                          apply: { [unowned self] up, rm in
                              var map = additions
                              for k in rm { map[k] = nil }
                              for (k, d) in up { if let t: Date = dec(d) { map[k] = t } }
                              if map != additions { additions = map }
                          }),
        ]
    }
}
