import Foundation

// A small atomic JSON file store used by the music library. One store owns one file.
// The file holds an envelope with a schemaVersion so later versions can migrate instead of guessing.

enum MusicJSONCoding {
    static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

struct MusicJSONEnvelope<Value: Codable & Sendable>: Codable, Sendable {
    var schemaVersion: Int
    var value: Value
}

/// A list read one element at a time: an element this build cannot read (a value a newer build added) is dropped, the rest load.
private struct MusicLossyElement<Element: Decodable>: Decodable {
    let element: Element?
    init(from decoder: Decoder) throws { element = try? Element(from: decoder) }
}

private struct MusicLossyShape<Element: Decodable>: Decodable {
    var schemaVersion: Int
    var value: [MusicLossyElement<Element>]
}

/// Lists that can be recovered element by element when the file as a whole does not decode.
protocol MusicLossyListDecoding {
    static func decodeLossily(_ data: Data) -> (version: Int, value: Self)?
}

extension Array: MusicLossyListDecoding where Element: Decodable {
    static func decodeLossily(_ data: Data) -> (version: Int, value: [Element])? {
        guard let s = try? MusicJSONCoding.makeDecoder().decode(MusicLossyShape<Element>.self, from: data) else { return nil }
        return (s.schemaVersion, s.value.compactMap(\.element))
    }
}

/// Serial background writer so encoding and disk work never block the main thread and writes never reorder.
private final class MusicJSONWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.laydio.music.JSONWriter", qos: .utility)

    func write<Value: Codable & Sendable>(_ value: Value, version: Int, to url: URL, wait: Bool) {
        let work: @Sendable () -> Void = {
            guard let data = try? MusicJSONCoding.makeEncoder().encode(MusicJSONEnvelope(schemaVersion: version, value: value)) else { return }
            try? data.write(to: url, options: .atomic)
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    func remove(_ url: URL) {
        queue.sync { try? FileManager.default.removeItem(at: url) }
    }

    func drain() { queue.sync {} }
}

@MainActor
final class MusicJSONStore<Value: Codable & Sendable> {
    let url: URL
    let schemaVersion: Int
    private let debounce: Duration
    private let writer = MusicJSONWriter()
    private var pending: Value?
    private var timer: Task<Void, Never>?
    /// The file on disk was written by a newer build, or could not be read. Saving would drop what this build cannot read, so this build leaves the file alone.
    private var newerOnDisk = false

    init(url: URL, schemaVersion: Int = 1, debounce: Duration = .seconds(1)) {
        self.url = url
        self.schemaVersion = schemaVersion
        self.debounce = debounce
    }

    /// Reads the file. A missing file gives nil. An unreadable file is moved aside to `*.bad` (so nothing is lost) and gives nil.
    func load() -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        // A file that exists but cannot be read is left exactly as it is, and nothing is saved over it (the in-memory value would be empty).
        guard let data = try? Data(contentsOf: url) else { newerOnDisk = true; return nil }
        if let env = try? MusicJSONCoding.makeDecoder().decode(MusicJSONEnvelope<Value>.self, from: data) {
            newerOnDisk = env.schemaVersion > schemaVersion
            return env.value
        }
        // One element this build cannot read must not empty the whole list: keep the rest, and keep the original file aside.
        if let lossy = Value.self as? any MusicLossyListDecoding.Type, let (version, value) = lossy.decodeLossily(data) as? (version: Int, value: Value) {
            newerOnDisk = version > schemaVersion
            if !newerOnDisk { keepAside() }   // a newer build's file is left in place untouched, so there is nothing to copy
            return value
        }
        newerOnDisk = false
        quarantine()
        return nil
    }

    /// Queues a save. Calls within the debounce window collapse into one write of the newest value.
    func save(_ value: Value) {
        guard !newerOnDisk else { return }
        pending = value
        guard timer == nil else { return }
        let delay = debounce
        timer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            if Task.isCancelled { return }
            self?.timerFired()
        }
    }

    private func timerFired() {
        timer = nil
        if let value = pending {
            pending = nil
            writer.write(value, version: schemaVersion, to: url, wait: false)
        }
    }

    /// Writes any queued value now and waits until everything is on disk.
    func flush() {
        timer?.cancel()
        timer = nil
        if let value = pending {
            pending = nil
            writer.write(value, version: schemaVersion, to: url, wait: true)
        } else {
            writer.drain()
        }
    }

    /// Drops anything queued and deletes the file and any quarantined copy.
    func delete() {
        newerOnDisk = false   // the file is gone: what is saved next is this build's own
        timer?.cancel()
        timer = nil
        pending = nil
        writer.remove(url)
        for n in 0...2 { writer.remove(rotatedBad(n)) }
    }

    private var badURL: URL { url.appendingPathExtension("bad") }

    /// Keeps the last three unreadable files (`.bad`, `.bad.1`, `.bad.2`), newest first, so a second failure does not destroy the first copy.
    private func rotatedBad(_ n: Int) -> URL { n == 0 ? badURL : badURL.appendingPathExtension(String(n)) }

    private func shiftBadCopies() {
        let fm = FileManager.default
        try? fm.removeItem(at: rotatedBad(2))
        for n in [1, 0] where fm.fileExists(atPath: rotatedBad(n).path) { try? fm.moveItem(at: rotatedBad(n), to: rotatedBad(n + 1)) }
    }

    private func quarantine() {
        shiftBadCopies()
        try? FileManager.default.moveItem(at: url, to: badURL)
    }

    private func keepAside() {
        shiftBadCopies()
        try? FileManager.default.copyItem(at: url, to: badURL)
    }
}
