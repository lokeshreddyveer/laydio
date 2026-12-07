#if DEBUG
import Foundation
#if os(iOS)
import UIKit
#endif

/// Deterministic library data for tests and for the Debug app on an isolated profile: songs, artists (two share one name with different ids), albums with a known track count (so some
/// are only partly saved), a listening history spread over the last year, followed artists, saved albums and playlists. Built from a size and nothing else, so two runs give the same library.
enum MusicLibraryFixture {
    struct Backup: Encodable {
        var liked: [MusicTrack] = []
        var history: [PlayRecord] = []
        var followedArtists: [MusicArtist] = []
        var savedAlbums: [MusicAlbum] = []
        var playlists: [LocalPlaylist] = []
    }

    static func artist(_ k: Int) -> MusicArtistRef { MusicArtistRef(id: "a\(k)", name: k == 1 ? "Echo" : (k == 2 ? "Echo" : "Artist \(k)")) }
    static func album(_ k: Int, _ j: Int) -> MusicAlbumRef { MusicAlbumRef(id: "al\(k)_\(j)", title: "Album \(k)-\(j)", artists: [artist(k)], releaseDate: "\(1990 + (k + j) % 35)-01-01", totalTracks: 10) }

    static func song(_ i: Int, artists: Int) -> MusicTrack {
        let k = i % artists + 1, j = (i / artists) % 2
        var t = MusicTrack(id: "s\(i)", providerID: "fixture", title: "Song \(i)", durationMs: Int64(150_000 + (i % 90) * 1000), artists: [artist(k)], album: album(k, j))
        t.trackNumber = i % 10 + 1
        return t
    }

    static func backup(songs n: Int, plays: Int? = nil, now: Date = Date()) -> Backup {
        let artists = max(8, n / 10)
        var b = Backup()
        b.liked = (0..<n).map { song($0, artists: artists) }
        let total = plays ?? n * 3
        b.history = (0..<total).map { p in
            let i = (p * 7) % n
            let day = (p * 13) % 400, minute = (p * 17) % 1440
            return PlayRecord(track: song(i, artists: artists), at: now.addingTimeInterval(-Double(day) * 86_400 - Double(minute) * 60), playedMs: 120_000)
        }
        b.followedArtists = (1...min(25, artists)).map { MusicArtist(id: "a\($0)", providerID: "fixture", name: artist($0).name) }
        b.savedAlbums = (1...min(30, artists)).map { k in
            let a = album(k, 0)
            return MusicAlbum(id: a.id, providerID: "fixture", title: a.title, artists: a.artists, releaseDate: a.releaseDate, totalTracks: 10)
        }
        b.playlists = (0..<12).map { p in LocalPlaylist(id: UUID(), name: "Playlist \(p)", tracks: (0..<20).map { song((p * 20 + $0) % n, artists: artists) }, created: now) }
        return b
    }

    static func data(songs n: Int, plays: Int? = nil, now: Date = Date()) -> Data {
        (try? MusicJSONCoding.makeEncoder().encode(backup(songs: n, plays: plays, now: now))) ?? Data()
    }
}

extension ExploreTestDriver {
    /// `libseed <songs>` fills the isolated library from the fixture; `library <tab> [scope]` opens a Your Library tab; `libpin <kind> <key>` pins or unpins.
    /// Songs with real covers that Explore loaded this run (the top songs preview), for the presentation fixtures; none before Explore has loaded.
    static func artwork() -> [MusicTrack] {
        let m = ExploreTestDriver.active
        let lists = [m?.preview, m?.independent, m?.community].compactMap { $0?.result?.primary?.rows }
        return lists.flatMap { $0 }.compactMap { if case .track(let t) = $0.item, !t.thumbnails.isEmpty { t } else { nil } }
    }

    static func hero(_ kind: HomeHero.Kind, art: [MusicTrack]) -> HomeHero {
        let t = art.first ?? MusicTrack(id: "fixture", providerID: "p", title: "A song with a long title for the hero", durationMs: 200_000, artists: [MusicArtistRef(id: "", name: "Singer")])
        let artist = t.artists.first?.name ?? "Singer"
        let album = MusicAlbum(id: "fixture-album", providerID: t.providerID, title: t.title, artists: t.artists, thumbnails: t.thumbnails)
        let item: HomeItem
        let reason: String
        switch kind {
        case .randomFavourite: item = HomeItem.make(t); reason = "You play \(artist) a lot"
        case .rediscover: item = HomeItem.make(t); reason = "You loved this and have not played it for a while"
        case .latestFromArtist: item = HomeItem.make(album); reason = "New from \(artist)"
        case .newRelease: item = HomeItem.make(album); reason = "A new release you might like"
        case .filmSoundtrack: item = HomeItem.make(album); reason = "From a film whose songs you play"
        case .playlist: item = HomeItem.make(MusicPlaylist(id: "fixture-pl", providerID: t.providerID, name: "Songs like \(artist)", thumbnails: t.thumbnails)); reason = "A playlist with artists you play"
        case .radioIdea: item = HomeItem.make(MusicArtist(id: "fixture-ar", providerID: t.providerID, name: artist, thumbnails: t.thumbnails)); reason = "Because you play \(artist)"
        }
        return HomeHero(kind: kind, item: item, reason: reason)
    }

    static func graphShelves(art: [MusicTrack]) -> [MusicFillShelf] {
        func tile(_ t: MusicTrack, _ kind: MusicFillTileKind, _ i: Int) -> MusicFillTile {
            let entity = MusicEntityID.provisional(kind: kind == .film ? .film : .person, providerUID: "fixture:\(kind.rawValue):\(i)")
            let image = t.thumbnails.max { $0.width < $1.width }?.url
            return MusicFillTile(entity: entity, kind: kind, title: kind == .film ? t.title : (t.artists.first?.name ?? "Person \(i)"), subtitle: kind == .film ? "2024 · Soundtrack" : "Singer", imageRef: image)
        }
        let pool = Array(art.prefix(8))
        guard pool.count >= 3 else { return [] }
        return [MusicFillShelf(id: "fill.personal.films", title: "Films with songs you saved", reason: "From the films of songs you play", scope: .personal, tiles: pool.enumerated().map { tile($1, .film, $0) }),
                MusicFillShelf(id: "fill.personal.singers", title: "Singers you play", reason: "The voices of songs you play", scope: .personal, tiles: pool.enumerated().map { tile($1, .singer, $0) })]
    }

    static func executeLibrary(_ line: String, hub: MusicHub) -> Bool {
        let w = line.split(separator: " ").map(String.init)
        switch w.first {
        case "tstate":
            #if os(macOS)
            var d: [String: Any] = MusicSongsNativeTable.Coordinator.active?.debugState() ?? ["table": "none"]
            #else
            var d: [String: Any] = ["table": "none"]
            #endif
            d["queue"] = hub.player.queue.count; d["queueUIDs"] = hub.player.queue.prefix(6).map(\.uid)
            d["liked"] = hub.library.liked.count; d["playing"] = hub.player.current?.uid ?? ""; d["playlistPending"] = MusicChromeState.shared.addToPlaylist?.count ?? 0
            d["section"] = hub.nav.section.rawValue
            if let j = try? JSONSerialization.data(withJSONObject: d) { try? j.write(to: URL(fileURLWithPath: "/tmp/laydio-table-state.json"), options: .atomic) }
            return true
        #if os(macOS)
        case "tmenu": _ = MusicSongsNativeTable.Coordinator.active?.debugMenu(w.dropFirst().joined(separator: " ")); return true
        case "thdr": _ = MusicSongsNativeTable.Coordinator.active?.debugHeader(w.dropFirst().joined(separator: " ")); return true
        case "tresize": if w.count > 2, let x = Double(w[2]) { MusicSongsNativeTable.Coordinator.active?.debugResize(w[1], CGFloat(x)) }; return true
        case "tmove": if w.count > 2, let i = Int(w[2]) { MusicSongsNativeTable.Coordinator.active?.debugMove(w[1], to: i) }; return true
        case "tscroll": MusicSongsNativeTable.Coordinator.active?.debugScroll(toRow: Int(w.dropFirst().first ?? "") ?? 0); return true
        #endif
        case "probe": if w.dropFirst().first == "off" { MusicPerfProbe.shared.stop() } else { MusicPerfProbe.shared.start() }; return true
        case "tclear": MusicChromeState.shared.addToPlaylist = nil; return true
        case "libseed": _ = try? hub.library.importJSON(MusicLibraryFixture.data(songs: Int(w.dropFirst().first ?? "") ?? 500)); return true
        case "section": if w.count > 1, let sec = MusicSection(rawValue: w[1]) { hub.nav.select(sec) }; return true
        // the remembered scroll offset of a page ("pagey Listen Now 1200"): the page scrolls there the next time it appears
        case "pagey": if w.count > 1, let y = Double(w.last ?? "") { NotificationCenter.default.post(name: MusicScrollMemory.testScroll, object: "screen:" + w.dropFirst().dropLast().joined(separator: " "), userInfo: ["y": y]) }; return true
        // silent playback for test runs: the song plays (and is measured) with the player's volume at zero
        case "mute": hub.player.volume = 0; return true
        // view body counts: "bodies start", then "bodies stop <label>" appends one line of counts to <folder>/laydio-bodies.txt
        case "bodies":
            if w.dropFirst().first == "start" { MusicBodyCounter.start() } else { MusicBodyCounter.stop(label: w.dropFirst(2).joined(separator: " ")) }
            return true
        // a like of a song the library does not hold, then its removal: the likes change, the lists do not
        case "likeother":
            let t = MusicTrack(id: "probe-like", providerID: "probe", title: "Probe like", durationMs: 200_000, artists: [MusicArtistRef(id: "", name: "Probe")])
            hub.library.toggleLike(t); hub.library.toggleLike(t); return true
        // a simulated download in progress (no request): "dlsim <ticks>"
        case "dlsim":
            let t = MusicTrack(id: "probe-download", providerID: "probe", title: "Probe download", durationMs: 200_000, artists: [MusicArtistRef(id: "", name: "Probe")])
            let n = Int(w.dropFirst().first ?? "") ?? 60
            Task { await hub.downloads.debugSimulate(t, ticks: n) }; return true
        case "next": hub.player.next(); return true
        // a probe song (never already there) into the first playlist and out again: playlist membership changes twice
        case "plmember":
            let t = MusicTrack(id: "probe-member", providerID: "probe", title: "Probe member", durationMs: 200_000, artists: [MusicArtistRef(id: "", name: "Probe")])
            let p = hub.library.playlists.first ?? hub.library.createPlaylist(name: "Probe", tracks: [])
            if hub.library.add([t], to: p.id) > 0, let fresh = hub.library.playlist(id: p.id), let i = fresh.tracks.lastIndex(where: { $0.uid == t.uid }) {
                hub.library.remove(at: IndexSet(integer: i), from: p.id)
            }
            return true
        // "pagekey <scroll key> <y>": scrolls the page remembered under that key (a Library tab is "library:<tab>")
        case "pagekey": if w.count > 2, let y = Double(w[2]) { NotificationCenter.default.post(name: MusicScrollMemory.testScroll, object: w[1], userInfo: ["y": y]) }; return true
        // frame timing on screen: "frames start", then "frames stop <label>" appends one line to /tmp/laydio-frames.txt
        case "frames":
            #if os(iOS)
            if w.dropFirst().first == "start" { DebugFrameMonitor.shared.start() } else { DebugFrameMonitor.shared.stop(label: w.dropFirst(2).joined(separator: " ")) }
            #endif
            return true
        // the system's low-memory notice, as the Simulator's Debug menu sends it: every cache that listens for it lets go
        case "memwarn":
            #if os(iOS)
            NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
            #endif
            return true
        case "playlib": let list = Array(hub.library.liked.prefix(20)); if !list.isEmpty { hub.play(list, at: 0) }; return true
        case "expand": hub.expandedPlayer = (w.count > 1 ? w[1] : "on") == "on"; return true
        case "consent": UserDefaults.app.set(true, forKey: MusicSetupGate.doneKey); hub.completeConsent(enabling: []); return true
        // radiomode live|songs: the Radio switch (touch screens)
        // opentop: opens the Top result of the current search the way a tap on its card does
        case "opentop": if let top = hub.searchModel.top, case .album(let a) = top { hub.open(.album(a), nameSearch: hub.searchModel.committed.isEmpty ? hub.searchModel.query : hub.searchModel.committed) }; return true
        case "radiomode": UserDefaults.app.set(w.count > 1 ? w[1] : "live", forKey: "laydio.radio.mode"); return true
        // settings <tab> [anchor]: opens Settings at a place, as a settings search result does (e.g. "settings plugins plugins.accounts")
        case "settings":
            if let tab = MusicSettingsTab(rawValue: w.dropFirst().first ?? "") { MusicChromeState.shared.openSettings(tab, anchor: w.count > 2 ? w[2] : nil) }
            return true
        // a hero of one kind, built from songs with real covers that Explore already loaded (open Explore first), to look at its presentation
        case "hero": if let kind = HomeHero.Kind(rawValue: w.dropFirst().first ?? "") { MusicHomeFeedModel.shared.debugShow(hero: Self.hero(kind, art: Self.artwork())) }; return true
        // the films-and-people block with covers that Explore already loaded
        case "graphfixture": MusicHomeFeedModel.shared.debugShow(graph: Self.graphShelves(art: Self.artwork())); return true
        // turn the window: "rotate landscape" or "rotate portrait"
        case "rotate":
            #if os(iOS)
            let landscape = w.dropFirst().first == "landscape"
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscapeRight : .portrait)) { _ in }
            }
            #endif
            return true
        // consent with the setup screen's recommended sources on (live network: for checking pages that need sources, such as Explore)
        case "consentdefault": UserDefaults.app.set(true, forKey: MusicSetupGate.doneKey); hub.completeConsent(enabling: MusicSetupPresets.defaultSet(providers: hub.registry.all)); return true
        case "search":
            // search <words…>: opens Search and runs the words; searchkind/searchscope/searchfilter/searchpodcast set the chip, the scope, the filters and the podcast tab
            let m = hub.searchModel; hub.nav.select(.search); m.query = w.dropFirst().joined(separator: " "); m.submit(); return true
        case "searchkind": if w.count > 1, let k = MusicSearchKind(rawValue: w[1]) { hub.nav.select(.search); hub.searchModel.kind = k }; return true
        case "searchscope": if w.count > 1, let k = MusicSearchScope(rawValue: w[1]) { hub.nav.select(.search); hub.searchModel.scope = k }; return true
        case "searchfilter":
            // searchfilter clear | language <raw> | genre <name> | type <kind> | years <from> <to> | favorites | downloaded | library | explicit
            var f = hub.searchModel.filters
            switch w.dropFirst().first ?? "" {
            case "clear": f.clear()
            case "language": f.language = w.count > 2 ? w[2] : nil
            case "genre": f.genre = w.dropFirst(2).joined(separator: " ")
            case "type": f.releaseType = w.count > 2 ? w[2] : nil
            case "years": f.yearFrom = w.count > 2 ? Int(w[2]) : nil; f.yearTo = w.count > 3 ? Int(w[3]) : f.yearFrom
            case "favorites": f.favorites.toggle()
            case "downloaded": f.downloaded.toggle()
            case "library": f.inLibrary.toggle()
            case "explicit": f.explicit.toggle()
            default: break
            }
            hub.searchModel.filters = f; return true
        case "searchpodcast": if w.count > 1, let k = MusicPodcastKind(rawValue: w[1]) { hub.searchModel.podcastKind = k }; return true
        case "libpin": if w.count > 2, let k = MusicAdditionKind(rawValue: w[1]) { hub.library.togglePin(k, w.dropFirst(2).joined(separator: " ")) }; return true
        case "library":
            if w.count > 1, let t = MusicLibraryTab(rawValue: w[1]) {
                var f = MusicLibraryPrefs().filter(t); f.scope = w.count > 2 && w[2] != "all" ? w[2] : nil; MusicLibraryPrefs().setFilter(f, for: t)
                if w.count > 3, let m = MusicLibraryViewMode(rawValue: w[3]) { MusicLibraryPrefs().setMode(m, for: t) }
                if w.count > 4, let so = MusicLibrarySort(rawValue: w[4]) { MusicLibraryPrefs().setSort(so, reversed: false, for: t) }
                hub.libraryTabRequest = (t, false); hub.nav.select(.library)
            }
            return true
        default: return false
        }
    }
}
/// Debug test runs only (LAYDIO_TESTING): how many times each instrumented view's body ran between "bodies start" and "bodies stop". A body that runs is work
/// SwiftUI did; counting them shows which state change reaches which views.
@MainActor enum MusicBodyCounter {
    private static var on = false
    private static var counts: [String: Int] = [:]
    static func tick(_ name: StaticString) { if on { counts["\(name)", default: 0] += 1 } }
    static func start() { guard ProcessInfo.processInfo.environment["LAYDIO_TESTING"] != nil else { return }; counts = [:]; on = true }
    static func stop(label: String) {
        guard on else { return }
        on = false
        let line = label + " " + counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ") + "\n"
        let url = URL(fileURLWithPath: ExploreTestDriver.folder).appendingPathComponent("laydio-bodies.txt")
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() } else { try? Data(line.utf8).write(to: url) }
    }
}

#if os(iOS)
/// Debug test runs only (LAYDIO_TESTING): every frame's interval on screen, from the display link. A frame that took more than one and a half of its budget is a hitch; its time past
/// the budget is hitch time. The summary line says frames, hitches, hitch time per second (Apple's measure: under 5 ms/s is good) and the longest frame.
@MainActor final class DebugFrameMonitor: NSObject {
    static let shared = DebugFrameMonitor()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0, began: CFTimeInterval = 0
    private var frames = 0, hitches = 0, hitchTime = 0.0, longest = 0.0

    func start() {
        guard ProcessInfo.processInfo.environment["LAYDIO_TESTING"] != nil else { return }
        link?.invalidate()
        last = 0; frames = 0; hitches = 0; hitchTime = 0; longest = 0; began = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick(_ l: CADisplayLink) {
        if last > 0 {
            let dt = l.timestamp - last
            let budget = max(l.targetTimestamp - l.timestamp, 1.0 / 120)
            frames += 1
            if dt > budget * 1.5 { hitches += 1; hitchTime += dt - budget }
            longest = max(longest, dt)
        }
        last = l.timestamp
    }

    func stop(label: String) {
        guard let l = link else { return }
        l.invalidate(); link = nil
        let seconds = max(CACurrentMediaTime() - began, 0.001)
        let line = String(format: "%@ frames=%d hitches=%d hitchTime=%.0fms ratio=%.1fms/s longest=%.0fms over=%.1fs\n", label, frames, hitches, hitchTime * 1000, hitchTime * 1000 / seconds, longest * 1000, seconds)
        let url = URL(fileURLWithPath: ExploreTestDriver.folder + "/laydio-frames.txt")
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() } else { try? Data(line.utf8).write(to: url) }
    }
}
#endif
#endif
