import Testing
import Foundation
@testable import Laydio

/// Earlier builds saved each Subsonic cover with the account's user, token and salt in the address. That login must not stay in saved data.
@MainActor @Suite(.serialized) struct SubsonicCoverScrubTests {
    private let server = SubsonicServer(id: "s1", address: "https://music.example.org", username: "ann", salt: "c19b2d", ownNetwork: false)
    private let old = "https://music.example.org/rest/getCoverArt?u=ann&t=0123456789abcdef0123456789abcdef&s=c19b2d&v=1.16.1&c=Laydio&f=json&id=al-9&size=300"

    private func track(_ cover: String) -> MusicTrack {
        MusicTrack(id: "s1~7", providerID: SubsonicAuth.providerID, title: "Song", durationMs: 1000,
                   artists: [MusicArtistRef(id: "a", name: "Ann", thumbnails: [MusicThumbnail(url: cover, width: 300, height: 300)])],
                   album: MusicAlbumRef(id: "al", title: "Al", thumbnails: [MusicThumbnail(url: cover, width: 300, height: 300)]),
                   thumbnails: [MusicThumbnail(url: cover, width: 300, height: 300)])
    }
    private func holdsNoLogin(_ t: MusicTrack) -> Bool {
        let all = t.thumbnails + t.artists.flatMap(\.thumbnails) + (t.album?.thumbnails ?? []) + (t.album?.artists.flatMap(\.thumbnails) ?? [])
        return !all.isEmpty && all.allSatisfy { !$0.url.contains("t=0123") && !$0.url.contains("c19b2d") && !$0.url.contains("u=ann") }
    }

    @Test func anOldSignedCoverAddressBecomesOneWithoutTheLogin() throws {
        let fixed = try #require(SubsonicCoverAddress.scrubbed(old, servers: [server]))
        let u = try #require(URL(string: fixed))
        let p = try #require(SubsonicCoverAddress.parse(u))
        #expect(p.serverID == "s1" && p.coverID == "al-9" && p.size == 300)
        #expect(!fixed.contains("c19b2d") && !fixed.contains("0123"))
        let other = SubsonicServer(id: "s2", address: "https://elsewhere.example", username: "bob", salt: "aa11bb", ownNetwork: false)
        let second = try #require(SubsonicCoverAddress.scrubbed(old, servers: [other, server]).flatMap(URL.init(string:)).flatMap(SubsonicCoverAddress.parse))
        #expect(second.serverID == "s1", "the server whose address it was, not the first one saved")
        #expect(SubsonicCoverAddress.scrubbed(old, servers: [other]) == nil, "a server that is not the origin is not guessed")
        #expect(SubsonicCoverAddress.scrubbed(old, servers: []) == nil, "an unknown server is left alone")
        #expect(SubsonicCoverAddress.scrubbed("https://music.example.org/art.png", servers: [server]) == nil)
        #expect(SubsonicCoverAddress.scrubbed(fixed, servers: [server]) == nil, "already clean")
    }

    @Test func aTrackIsScrubbedEverywhereItHoldsACover() throws {
        let t = track(old)
        let fixed = try #require(t.scrubbingSubsonicLogins(servers: [server]))
        #expect(holdsNoLogin(fixed))
        #expect(fixed.uid == t.uid && fixed.title == t.title)
        #expect(fixed.scrubbingSubsonicLogins(servers: [server]) == nil)
    }

    @Test func theLibraryAndTheQueueLoseTheLoginOnce() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("scrub-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "scrub.\(UUID().uuidString)"
        let defaults = try #require(TestDefaults.make(suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        SubsonicServers.save([server], defaults)
        let hub = MusicHub(directory: root, defaults: defaults)
        hub.player.stopAndClear()
        let t = track(old)
        hub.library.toggleLike(t)
        _ = hub.library.createPlaylist(name: "Mix", tracks: [t])
        _ = hub.player.enqueue([t])
        defaults.removeObject(forKey: "music.subsonic.coverLoginScrub.v1")

        hub.scrubSavedSubsonicLogins()

        #expect(hub.library.liked.allSatisfy(holdsNoLogin))
        #expect(hub.library.playlists.flatMap(\.tracks).allSatisfy(holdsNoLogin))
        #expect(hub.player.queue.allSatisfy(holdsNoLogin))
        #expect(defaults.bool(forKey: "music.subsonic.coverLoginScrub.v1"))
    }

    @Test func aCoverAddressNeverComesOutOfAFileWithTheLogin() throws {
        // Any decoded cover: a known server's becomes the credential-free address, an unknown one's is cut down to the cover id and size.
        let known = SubsonicCoverAddress.sanitized(old, servers: [server])
        #expect(known.hasPrefix("laydio-subsonic://s1/") && !known.contains("c19b2d"))
        let cut = SubsonicCoverAddress.sanitized(old, servers: [])
        #expect(!cut.contains("c19b2d") && !cut.contains("0123") && !cut.contains("u=ann") && cut.contains("id=al-9"))
        #expect(SubsonicCoverAddress.sanitized("https://music.example.org/art.png", servers: []) == "https://music.example.org/art.png")
        let json = Data(#"{"url":"\#(old)","width":300,"height":300}"#.utf8)
        let t = try JSONDecoder().decode(MusicThumbnail.self, from: json)
        #expect(!t.url.contains("c19b2d") && t.width == 300)
        #expect(try JSONDecoder().decode(MusicThumbnail.self, from: Data(#"{"url":"https://x.example/a.jpg"}"#.utf8)).url == "https://x.example/a.jpg")
    }

    @Test func savedAlbumsArtistsAndDownloadSidecarsLoseTheLoginOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("scrub-all-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "scrub.all.\(UUID().uuidString)"
        let defaults = try #require(TestDefaults.make(suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        // Lists an earlier build saved, with the login in every cover (the old build wrote them without any cleaning).
        let thumb = [MusicThumbnail(url: old, width: 300, height: 300)]
        let albums = MusicJSONStore<[MusicAlbum]>(url: root.appendingPathComponent("albums.json"), debounce: .milliseconds(1))
        albums.save([MusicAlbum(id: "al", providerID: SubsonicAuth.providerID, title: "Al", thumbnails: thumb)]); albums.flush()
        let artists = MusicJSONStore<[MusicArtist]>(url: root.appendingPathComponent("artists.json"), debounce: .milliseconds(1))
        artists.save([MusicArtist(id: "a", providerID: SubsonicAuth.providerID, name: "Ann", thumbnails: thumb)]); artists.flush()
        func leaked() -> Bool {
            let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            return files.contains { (try? String(contentsOf: $0, encoding: .utf8))?.contains("c19b2d") == true }
        }
        #expect(leaked(), "the seeded files carry the login")
        SubsonicServers.save([server], defaults)
        let hub = MusicHub(directory: root, defaults: defaults)
        #expect(hub.library.savedAlbums.first?.thumbnails.first?.url.contains("c19b2d") == false, "already clean in memory when it loads")
        defaults.removeObject(forKey: "music.subsonic.coverLoginScrub.v1")
        hub.scrubSavedSubsonicLogins()
        hub.library.flush()
        #expect(!leaked(), "albums.json and artists.json no longer hold the login")
    }
}
