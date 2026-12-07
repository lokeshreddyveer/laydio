import Foundation
import Observation

/// One kind of thing that is kept the same on every device (liked songs, playlists, plays, ...), described by how to read it, apply a change to it and
/// tell whether it changed. The library and the other stores each provide theirs; the engine knows nothing about what a song is.
@MainActor
struct MusicSyncKind {
    let name: String
    /// Goes up whenever the local items change, so an unchanged kind is not read and encoded again.
    let revision: @MainActor () -> Int
    /// Every local item as key and JSON.
    let read: @MainActor () -> [String: Data]
    /// Puts other devices' changes into the local items.
    let apply: @MainActor (_ upserts: [String: Data], _ removals: Set<String>) -> Void
    /// When the item with this key was added here, if known (so a first sync does not make old things look new).
    var addedAt: @MainActor (String) -> Date? = { _ in nil }
    /// False for a key that is only missing locally because it aged out of what this kind keeps (not a removal).
    var retains: @MainActor (String) -> Bool = { _ in true }
    /// The least time between two writes of this kind's file (plays change all the time and are the biggest file).
    var minWriteInterval: TimeInterval = 4
}

private struct MusicCloudSyncState: Codable {
    var device = UUID().uuidString
    var baselines: [String: MusicSyncMap] = [:]
}

/// Keeps this device's music data the same as the person's other devices through a shared folder (iCloud Drive). Each device writes one file per
/// kind and reads the others'; `MusicSyncMerge` decides who wins. Shared by Mac, iPhone and iPad.
@MainActor @Observable
final class MusicCloudSync {
    enum Status: Equatable, Sendable { case off, unavailable, idle(last: Date?), syncing }
    private(set) var status: Status = .off

    @ObservationIgnored private var kinds: [MusicSyncKind]
    @ObservationIgnored private(set) var io: MusicSyncIO?
    @ObservationIgnored private let stateURL: URL
    @ObservationIgnored private var state: MusicCloudSyncState
    @ObservationIgnored private var cache: [String: (rev: Int, data: [String: Data])] = [:]
    @ObservationIgnored private var dirty = Set<String>()
    @ObservationIgnored private var lastWrite: [String: Date] = [:]
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var last: Date?
    @ObservationIgnored private var poller: Task<Void, Never>?
    @ObservationIgnored private let drive = MusicICloudDrive()
    @ObservationIgnored private var seen = [String: Int]()

    init(kinds: [MusicSyncKind], stateURL: URL) {
        self.kinds = kinds
        self.stateURL = stateURL
        if let d = try? Data(contentsOf: stateURL), let s = try? JSONDecoder().decode(MusicCloudSyncState.self, from: d) { state = s } else { state = MusicCloudSyncState() }
    }

    static let defaultsKey = "music.sync.icloud"
    /// Scales the least time between writes of a kind (tests use 0 so one round can write twice).
    @ObservationIgnored var writeSpacing: Double = 1
    var deviceID: String { state.device }

    /// Forgets what was agreed with the other devices (after a wipe), so the next start treats this device as new instead of sending removals.
    func forgetState() {
        state.baselines = [:]; cache = [:]; dirty = []; seen = [:]
        try? FileManager.default.removeItem(at: stateURL)
    }

    // MARK: running

    /// Starts keeping this device in step through iCloud Drive. Does nothing (and says `unavailable`) when iCloud cannot be used.
    func start() {
        guard poller == nil else { return }
        status = .syncing
        poller = Task { [weak self] in
            guard let folder = await MusicICloudDrive.folder() else { self?.status = .unavailable; self?.poller = nil; return }
            guard let self else { return }
            self.use(folder: folder)
            self.drive.watch { [weak self] in self?.request() }
            await self.sync()
            // A cheap look every few seconds for local changes (a number compare per kind); the heavy work only runs when something moved.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                if Task.isCancelled { break }
                if self.localMoved() || !self.dirty.isEmpty { await self.sync() }
            }
        }
    }

    /// Starts on a plain folder (tests, or a different transport).
    func use(folder: URL) { io = MusicSyncIO(folder: folder) }

    func stop() {
        poller?.cancel(); poller = nil
        drive.stop()
        status = .off
    }

    /// Something changed elsewhere, or the app came back to the front: look now.
    func request() { Task { await sync() } }

    private func localMoved() -> Bool {
        for k in kinds where seen[k.name] != k.revision() { return true }
        return false
    }

    // MARK: one round

    /// Reads what the other devices wrote, merges, applies, and writes this device's files. Rounds never overlap; a request during one runs one more.
    func sync() async {
        guard io != nil else { return }
        if running { again = true; return }
        running = true
        status = .syncing
        repeat {
            again = false
            await pass()
        } while again
        running = false
        last = Date()
        status = .idle(last: last)
    }

    private func pass() async {
        guard let io else { return }
        let now = Date()
        var current = [String: [String: Data]]()
        var base = [String: MusicSyncMap]()
        for k in kinds {
            let rev = k.revision()
            seen[k.name] = rev
            let cur: [String: Data]
            if let c = cache[k.name], c.rev == rev { cur = c.data } else { cur = k.read(); cache[k.name] = (rev, cur) }
            current[k.name] = cur
            let b = state.baselines[k.name] ?? [:]
            let changes = MusicSyncMerge.localChanges(current: cur, baseline: b, now: now, addedAt: k.addedAt, retains: k.retains)
            base[k.name] = b.merging(changes) { _, new in new }
        }
        let names = kinds.map(\.name), me = state.device
        let remotes = await Task.detached(priority: .utility) { io.readRemote(kinds: names, excluding: me) }.value

        for k in kinds {
            var merged = MusicSyncMerge.pruned(MusicSyncMerge.resolve([base[k.name] ?? [:]] + (remotes[k.name] ?? [])), now: now)
            let plan = MusicSyncMerge.plan(merged: merged, current: current[k.name] ?? [:], retains: k.retains)
            if !plan.upserts.isEmpty || !plan.removals.isEmpty {
                k.apply(plan.upserts, plan.removals)
                // What the local store now holds is how it spells those items; keep that spelling so the next round sees no change to send back.
                let after = k.read()
                for key in plan.upserts.keys { if let p = after[key], merged[key] != nil { merged[key]?.payload = p } }
                cache[k.name] = (k.revision(), after)
                seen[k.name] = k.revision()
            }
            if merged != state.baselines[k.name] { dirty.insert(k.name) }
            state.baselines[k.name] = merged
        }
        saveState()

        for k in kinds where dirty.contains(k.name) {
            if let t = lastWrite[k.name], now.timeIntervalSince(t) < k.minWriteInterval * writeSpacing { continue }
            let file = MusicSyncFile(device: me, kind: k.name, written: now, entries: state.baselines[k.name] ?? [:])
            let ok = await Task.detached(priority: .utility) { io.write(file) }.value
            if ok { dirty.remove(k.name); lastWrite[k.name] = now }
        }
    }

    private func saveState() {
        guard let d = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: stateURL, options: .atomic)
    }
}
