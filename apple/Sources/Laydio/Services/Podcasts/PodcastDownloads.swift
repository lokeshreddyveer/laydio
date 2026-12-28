import Foundation
import Observation

/// One episode's download, observed on its own so a progress step redraws only the row that shows it, never the whole list.
@MainActor @Observable final class PodcastDownloadItem {
    enum State: Equatable { case queued, downloading(Double), done, failed }
    let ref: PodcastEpisodeRef
    fileprivate(set) var state: State
    fileprivate(set) var bytes: Int64 = 0
    init(ref: PodcastEpisodeRef, state: State) { self.ref = ref; self.state = state }
}

/// Episodes saved for listening offline. The episode's own audio file, fetched straight from the feed's address (never through the music resolver), two at a time,
/// kept in Application Support out of iCloud backups, listed in a small index so they survive a relaunch. The player plays the saved file when there is one.
@MainActor @Observable final class PodcastDownloads {
    static let concurrent = 2
    static let maxBytes: Int64 = 1_500_000_000

    /// itemID → item. Changes only when an episode is added or removed; progress changes inside the item.
    private(set) var items: [String: PodcastDownloadItem] = [:]
    /// Saved and saving episodes, newest request first (the Downloaded shelf).
    private(set) var order: [String] = []

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let download: @Sendable (URL, @escaping @Sendable (Int64, Int64?) -> Void) async throws -> URL
    @ObservationIgnored private var running: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var runs: [String: UUID] = [:]

    init(directory: URL = PodcastDownloads.defaultDirectory,
         download: @escaping @Sendable (URL, @escaping @Sendable (Int64, Int64?) -> Void) async throws -> URL = PodcastDownloads.networkDownload) {
        self.directory = directory; self.download = download
        loadIndex()
    }

    static var defaultDirectory: URL { StorageService.applicationSupport.appendingPathComponent("PodcastDownloads", isDirectory: true) }

    static let networkDownload: @Sendable (URL, @escaping @Sendable (Int64, Int64?) -> Void) async throws -> URL = { url, progress in
        var r = URLRequest(url: url, timeoutInterval: 60); r.setValue("Laydio", forHTTPHeaderField: "User-Agent")
        let result = try await HTTPClient.app.download(r, maxBytes: PodcastDownloads.maxBytes, progress: progress)
        guard (200..<300).contains(result.status), let file = result.fileURL else { throw PodcastError.downloadFailed }
        return file
    }

    // MARK: reading

    func item(_ itemID: String) -> PodcastDownloadItem? { items[itemID] }
    func isSaved(_ itemID: String) -> Bool { items[itemID]?.state == .done }
    var saved: [PodcastEpisodeRef] { order.compactMap { items[$0] }.filter { $0.state == .done }.map(\.ref) }
    var totalBytes: Int64 { items.values.filter { $0.state == .done }.reduce(0) { $0 + $1.bytes } }

    /// The saved file, when it is complete and still on disk.
    func localFile(for itemID: String) -> URL? {
        guard isSaved(itemID) else { return nil }
        let f = file(itemID)
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    // MARK: changing

    func start(_ ref: PodcastEpisodeRef) {
        if let i = items[ref.itemID], i.state != .failed { return }
        let item = PodcastDownloadItem(ref: ref, state: .queued)
        items[ref.itemID] = item
        order.removeAll { $0 == ref.itemID }; order.insert(ref.itemID, at: 0)
        saveIndex()
        pump()
    }

    func cancel(_ itemID: String) {
        running[itemID]?.cancel(); running[itemID] = nil; runs[itemID] = nil
        if items[itemID]?.state != .done { items[itemID] = nil; order.removeAll { $0 == itemID }; saveIndex() }
        pump()
    }

    func remove(_ itemID: String) {
        running[itemID]?.cancel(); running[itemID] = nil; runs[itemID] = nil
        try? FileManager.default.removeItem(at: file(itemID))
        items[itemID] = nil; order.removeAll { $0 == itemID }
        saveIndex(); pump()
    }

    func removeAll() { for id in order { remove(id) } }

    /// Starts queued downloads while fewer than `concurrent` run.
    private func pump() {
        let waiting = order.reversed().filter { items[$0]?.state == .queued && running[$0] == nil }
        for id in waiting where running.count < Self.concurrent {
            guard let item = items[id] else { continue }
            item.state = .downloading(0)
            let fetch = download, target = file(id), url = item.ref.audioURL
            let box = WeakDownloads(self)
            let run = UUID()
            runs[id] = run   // only the run that is current may report back: a cancelled one finishing late must not touch the new download
            running[id] = Task { [weak self] in
                // Progress arrives on the session's queue; it reaches the item only in steps of 2 % (a few dozen updates a file, never one per packet).
                let step = ProgressStep()
                do {
                    let temp = try await fetch(url) { done, total in
                        guard let total, total > 0, let f = step.next(Double(done) / Double(total)) else { return }
                        Task { @MainActor in box.value?.progressed(id, f, run: run) }
                    }
                    try Task.checkCancellation()
                    guard self?.runs[id] == run else { try? FileManager.default.removeItem(at: temp); return }
                    let fm = FileManager.default
                    try? fm.removeItem(at: target)
                    try fm.moveItem(at: temp, to: target)
                    let size = (try? fm.attributesOfItem(atPath: target.path)[.size] as? Int64) ?? 0
                    self?.finished(id, run: run, bytes: size)
                } catch {
                    self?.failed(id, run: run, cancelled: Task.isCancelled)
                }
            }
        }
    }

    fileprivate func progressed(_ id: String, _ f: Double, run: UUID) {
        guard runs[id] == run, let item = items[id], case .downloading = item.state else { return }
        item.state = .downloading(f)
    }

    private func finished(_ id: String, run: UUID, bytes: Int64) {
        guard runs[id] == run else { return }
        running[id] = nil; runs[id] = nil
        guard let item = items[id] else { try? FileManager.default.removeItem(at: file(id)); pump(); return }
        item.state = .done; item.bytes = bytes
        saveIndex(); pump()
    }

    private func failed(_ id: String, run: UUID, cancelled: Bool) {
        guard runs[id] == run else { return }
        running[id] = nil; runs[id] = nil
        if !cancelled, let item = items[id] { item.state = .failed }
        saveIndex(); pump()
    }

    // MARK: disk

    private struct IndexEntry: Codable { var ref: PodcastEpisodeRef; var bytes: Int64 }

    private func ensureDirectory() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: directory.path) else { return }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var d = directory; var v = URLResourceValues(); v.isExcludedFromBackup = true; try? d.setResourceValues(v)
    }

    private func file(_ itemID: String) -> URL {
        let safe = itemID.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        return directory.appendingPathComponent(String(safe.prefix(120)) + ".audio")
    }

    private var indexFile: URL { directory.appendingPathComponent("index.json") }

    /// Only finished downloads are kept in the index: an interrupted one is started again by the person, never resumed by itself in the background.
    private func saveIndex() {
        ensureDirectory()
        let entries = order.compactMap { id in items[id].flatMap { $0.state == .done ? IndexEntry(ref: $0.ref, bytes: $0.bytes) : nil } }
        try? JSONEncoder().encode(entries).write(to: indexFile, options: .atomic)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexFile), let entries = try? JSONDecoder().decode([IndexEntry].self, from: data) else { return }
        for e in entries where FileManager.default.fileExists(atPath: file(e.ref.itemID).path) {
            let item = PodcastDownloadItem(ref: e.ref, state: .done); item.bytes = e.bytes
            items[e.ref.itemID] = item; order.append(e.ref.itemID)
        }
    }
}

/// Lets a progress value through only when it moved by at least 2 % (thread-safe: the session calls from its own queue).
private final class ProgressStep: @unchecked Sendable {
    private let lock = NSLock(); private var last = -1.0
    func next(_ f: Double) -> Double? {
        lock.lock(); defer { lock.unlock() }
        guard f - last >= 0.02 || (f >= 1 && last < 1) else { return nil }
        last = f; return f
    }
}

private final class WeakDownloads: @unchecked Sendable {
    weak var value: PodcastDownloads?
    init(_ v: PodcastDownloads) { value = v }
}
