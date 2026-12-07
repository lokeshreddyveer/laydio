import Foundation

/// Reads and writes the sync files in the shared folder (iCloud Drive's container for Laydio, or any folder in a test). Every access goes through a
/// file coordinator, which is what makes it safe while iCloud is itself moving the same file.
struct MusicSyncIO: Sendable {
    let folder: URL

    /// `<kind>.<device>.json`
    static func fileName(kind: String, device: String) -> String { "\(kind).\(device).json" }

    private func coordinatedRead(_ url: URL) -> Data? {
        var out: Data?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &err) { u in out = try? Data(contentsOf: u) }
        return err == nil ? out : nil
    }

    /// Every other device's picture of each kind. A file iCloud has not finished downloading is asked for and skipped this time; the change
    /// notification that follows its arrival runs the sync again.
    func readRemote(kinds: [String], excluding me: String) -> [String: [MusicSyncMap]] {
        let fm = FileManager.default
        var out = [String: [MusicSyncMap]]()
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names {
            // iCloud lists a file that is not on this device yet as ".name.icloud": ask for the real one.
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                try? fm.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(real))
                continue
            }
            guard name.hasSuffix(".json") else { continue }
            let url = folder.appendingPathComponent(name)
            if let v = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]), let s = v.ubiquitousItemDownloadingStatus, s != .current {
                try? fm.startDownloadingUbiquitousItem(at: url)
                continue
            }
            guard let data = coordinatedRead(url), let file = try? MusicJSONCoding.makeDecoder().decode(MusicSyncFile.self, from: data),
                  file.device != me, kinds.contains(file.kind) else { continue }
            out[file.kind, default: []].append(file.entries)
        }
        return out
    }

    /// One named file (the handoff state), or nil when it is not here yet. A file iCloud has not downloaded is asked for.
    func readRaw(_ name: String) -> Data? {
        let url = folder.appendingPathComponent(name)
        if let v = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]), let s = v.ubiquitousItemDownloadingStatus, s != .current {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            return nil
        }
        return coordinatedRead(url)
    }

    @discardableResult
    func writeRaw(_ name: String, _ data: Data) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        var ok = false
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in ok = (try? data.write(to: u, options: .atomic)) != nil }
        return ok && err == nil
    }

    /// Writes this device's file for one kind. False when it could not be written.
    @discardableResult
    func write(_ file: MusicSyncFile) -> Bool {
        guard let data = try? MusicJSONCoding.makeEncoder().encode(file) else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(Self.fileName(kind: file.kind, device: file.device))
        var ok = false
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in ok = (try? data.write(to: u, options: .atomic)) != nil }
        return ok && err == nil
    }
}

/// Finds Laydio's iCloud Drive folder and tells when another device has changed something in it.
@MainActor
final class MusicICloudDrive {
    nonisolated static let containerID = "iCloud.com.laydio.music"
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []

    /// The shared folder, or nil when iCloud is off, the person is signed out, or this build is not allowed to use it.
    static func folder() async -> URL? {
        await Task.detached(priority: .utility) { () -> URL? in
            guard let root = FileManager.default.url(forUbiquityContainerIdentifier: containerID) else { return nil }
            let dir = root.appendingPathComponent("Sync", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }.value
    }

    /// Calls `changed` whenever the folder's files change (another device wrote one, or a download finished).
    func watch(_ changed: @escaping @MainActor () -> Void) {
        stop()
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        q.predicate = NSPredicate(format: "%K LIKE '*.json'", NSMetadataItemFSNameKey)
        for name in [NSNotification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: q, queue: .main) { _ in
                MainActor.assumeIsolated { changed() }
            })
        }
        q.start()
        query = q
    }

    func stop() {
        query?.stop(); query = nil
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
    }
}
