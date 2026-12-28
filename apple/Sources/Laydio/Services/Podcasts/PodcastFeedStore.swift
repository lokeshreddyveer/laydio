import Foundation

/// One answer of a conditional feed request: the body (nil for 304 Not Modified), the status and the validators the server sent.
struct PodcastFeedResponse: Sendable {
    var data: Data?
    var status: Int
    var etag: String?
    var lastModified: String?
}

/// Where feeds come from and how long they are trusted. The show page, "New from your shows" and the language shelves all read through one store, so:
/// - the same feed asked for twice at once is fetched once (the second caller waits for the first);
/// - a feed read in the last `freshFor` is answered from memory without the network;
/// - an older one is asked for again with its ETag / Last-Modified, and a 304 keeps the parsed copy;
/// - parsing happens off the main thread (the store is an actor);
/// - the raw bytes of the last good read are kept on disk (bounded) so a show still opens offline.
/// Memory holds at most `memoryLimit` parsed feeds; the oldest read goes first.
actor PodcastFeedStore {
    struct Entry { var feed: PodcastFeed; var etag: String?; var lastModified: String?; var checked: Date; var used: Date }

    static let freshFor: TimeInterval = 20 * 60
    static let memoryLimit = 40
    static let diskLimit = 80
    static let maxFeedBytes = 40_000_000

    private let fetch: @Sendable (URL, String?, String?) async throws -> PodcastFeedResponse
    private let directory: URL?
    private let now: @Sendable () -> Date
    private var memory: [URL: Entry] = [:]
    private var inFlight: [URL: Task<PodcastFeed, Error>] = [:]
    /// Network requests made (for tests and diagnostics).
    private(set) var requests = 0

    init(directory: URL? = PodcastFeedStore.defaultDirectory, now: @escaping @Sendable () -> Date = { Date() },
         fetch: @escaping @Sendable (URL, String?, String?) async throws -> PodcastFeedResponse = PodcastFeedStore.networkFetch) {
        self.directory = directory; self.now = now; self.fetch = fetch
    }

    static var defaultDirectory: URL { StorageService.caches.appendingPathComponent("podcast-feeds", isDirectory: true) }

    /// The real request: a conditional GET through the app's HTTP client (its proxy and DNS settings apply).
    static let networkFetch: @Sendable (URL, String?, String?) async throws -> PodcastFeedResponse = { url, etag, modified in
        var r = URLRequest(url: url, timeoutInterval: 25)
        r.setValue("Laydio", forHTTPHeaderField: "User-Agent")
        if let etag { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let modified { r.setValue(modified, forHTTPHeaderField: "If-Modified-Since") }
        let (data, response) = try await HTTPClient.app.fetch(r, maxBytes: maxFeedBytes)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        return PodcastFeedResponse(data: status == 304 ? nil : data, status: status, etag: http?.value(forHTTPHeaderField: "ETag"),
                                   lastModified: http?.value(forHTTPHeaderField: "Last-Modified"))
    }

    /// The feed, from memory when fresh, else from the network (conditionally), else from the disk copy when the network fails.
    /// `refresh` skips the freshness window (pull to refresh) but still sends the validators.
    func feed(_ url: URL, refresh: Bool = false) async throws -> PodcastFeed {
        let t = now()
        if !refresh, var e = memory[url], t.timeIntervalSince(e.checked) < Self.freshFor { e.used = t; memory[url] = e; return e.feed }
        if let running = inFlight[url] { return try await running.value }
        let task = Task { try await self.load(url) }
        inFlight[url] = task
        defer { inFlight[url] = nil }
        return try await task.value
    }

    /// The parsed copy already held (memory, then disk), without any request: what a list shows while the network answers.
    func cached(_ url: URL) -> PodcastFeed? {
        if let e = memory[url] { return e.feed }
        return diskFeed(url)?.feed
    }

    /// Drops everything held for one feed (unfollowed and asked to forget, or a test).
    func forget(_ url: URL) {
        memory[url] = nil
        if let f = file(url) { try? FileManager.default.removeItem(at: f) }
    }

    private func load(_ url: URL) async throws -> PodcastFeed {
        let known = memory[url] ?? diskFeed(url)
        do {
            requests += 1
            let r = try await fetch(url, known?.etag, known?.lastModified)
            if r.status == 304, var k = known {
                k.checked = now(); k.used = now(); store(url, k); return k.feed
            }
            guard (200..<300).contains(r.status) || r.status == 0, let data = r.data else { throw PodcastError.notAFeed }
            guard let feed = PodcastParser.parse(data) else { throw PodcastError.notAFeed }
            let e = Entry(feed: feed, etag: r.etag, lastModified: r.lastModified, checked: now(), used: now())
            store(url, e)
            writeDisk(url, data: data, etag: r.etag, lastModified: r.lastModified)
            return feed
        } catch {
            // Offline or the host failed: the last good copy still opens the show. A feed never read before has nothing to fall back to.
            if let k = known { var k = k; k.used = now(); store(url, k); return k.feed }
            throw error
        }
    }

    private func store(_ url: URL, _ e: Entry) {
        memory[url] = e
        if memory.count > Self.memoryLimit, let oldest = memory.min(by: { $0.value.used < $1.value.used })?.key { memory[oldest] = nil }
    }

    // MARK: disk copy

    private struct Meta: Codable { var etag: String?; var lastModified: String?; var saved: Date; var url: String? }

    /// A fixed-length name from the whole address, so two long addresses that start the same never share a file. (The address is also kept in the
    /// meta file and checked on read, so even a hash clash only costs a cache miss.)
    static func fileName(for url: URL) -> String {
        var a: UInt64 = 0xcbf29ce484222325, b: UInt64 = 0x84222325cbf29ce4
        for byte in url.absoluteString.utf8 {
            a = (a ^ UInt64(byte)) &* 0x100000001b3
            b = (b &+ UInt64(byte)) &* 0x9E3779B97F4A7C15
            b ^= b >> 29
        }
        return String(a, radix: 16, uppercase: false).leftPadded(16) + String(b, radix: 16).leftPadded(16)
    }

    private func file(_ url: URL) -> URL? {
        guard let directory else { return nil }
        return directory.appendingPathComponent(Self.fileName(for: url) + ".xml")
    }

    private func diskFeed(_ url: URL) -> Entry? {
        guard let f = file(url) else { return nil }
        let meta = (try? Data(contentsOf: f.appendingPathExtension("json"))).flatMap { try? JSONDecoder().decode(Meta.self, from: $0) }
        // A copy written for another address (or without one recorded) is not this feed's.
        guard meta?.url == url.absoluteString, let data = try? Data(contentsOf: f), let feed = PodcastParser.parse(data) else { return nil }
        // A disk copy is never "fresh": it is only a fallback and a set of validators, so the next read still asks the network.
        let e = Entry(feed: feed, etag: meta?.etag, lastModified: meta?.lastModified, checked: .distantPast, used: now())
        store(url, e)
        return e
    }

    private func writeDisk(_ url: URL, data: Data, etag: String?, lastModified: String?) {
        guard let directory, let f = file(url) else { return }
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            var d = directory; var v = URLResourceValues(); v.isExcludedFromBackup = true; try? d.setResourceValues(v)
        }
        try? data.write(to: f, options: .atomic)
        try? JSONEncoder().encode(Meta(etag: etag, lastModified: lastModified, saved: now(), url: url.absoluteString)).write(to: f.appendingPathExtension("json"), options: .atomic)
        trimDisk(directory)
    }

    /// Keeps the newest `diskLimit` feeds.
    private func trimDisk(_ directory: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let feeds = items.filter { $0.pathExtension == "xml" }
        guard feeds.count > Self.diskLimit else { return }
        let dated = feeds.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }.sorted { $0.1 > $1.1 }
        for (u, _) in dated.dropFirst(Self.diskLimit) { try? fm.removeItem(at: u); try? fm.removeItem(at: u.appendingPathExtension("json")) }
    }
}

private extension String {
    func leftPadded(_ n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}
