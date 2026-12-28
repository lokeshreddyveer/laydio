import Foundation
import Observation

/// What Smart offline keeps on the device, worked out from the person's listening. Pure: no files, no network, so it can be tested.
enum MusicSmartOfflinePlan {
    /// Songs worth having offline, most wanted first: liked songs and the ones played most and most lately.
    nonisolated static func wanted(liked: [MusicTrack], history: [PlayRecord], now: Date, isBlocked: (MusicTrack) -> Bool) -> [(track: MusicTrack, score: Double)] {
        var score = [String: Double](), track = [String: MusicTrack]()
        for r in history where r.playedMs >= 30_000 {
            let days = max(0, now.timeIntervalSince(r.at) / 86_400)
            score[r.track.uid, default: 0] += 0.2 + (days < 30 ? 1.0 : 0) + (days < 7 ? 0.5 : 0)
            track[r.track.uid] = r.track
        }
        for (i, t) in liked.prefix(200).enumerated() {
            score[t.uid, default: 0] += 1.5 + (i < 30 ? 0.5 : 0)   // the liked list is newest first
            track[t.uid] = t
        }
        return score.compactMap { uid, s -> (MusicTrack, Double)? in
            guard let t = track[uid], t.providerID != LocalFilesProvider.providerID, t.providerID != SoundCloudProvider.providerID, !isBlocked(t) else { return nil }
            return (t, s)
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.uid < $1.0.uid }
    }

    /// Which of the songs Smart offline saved to remove so what it keeps fits the limit: the least wanted go first. Songs it does not manage are never listed.
    nonisolated static func evictions(managed: [(uid: String, bytes: Int64, score: Double)], limit: Int64) -> [String] {
        var total = managed.reduce(Int64(0)) { $0 + $1.bytes }
        var out: [String] = []
        for m in managed.sorted(by: { $0.score < $1.score }) where total > limit {
            out.append(m.uid); total -= m.bytes
        }
        return out
    }

    /// How many more songs fit under the limit, counting what is already saved and what is waiting to be.
    nonisolated static func room(limit: Int64, used: Int64, queued: Int, perSong: Int64 = 8 * 1024 * 1024) -> Int {
        max(0, Int((limit - used) / perSong) - queued)
    }
}

/// Smart offline: while the person allows it, the songs they are most likely to want are saved for offline play, within a storage limit, on Wi-Fi by default, and the least
/// wanted of them are removed when the limit is reached. It only ever removes songs it saved itself. Off until the person turns it on. Shared by Mac, iPhone and iPad.
@MainActor @Observable
final class MusicSmartOffline {
    static let onKey = "music.smartOffline.on"
    static let wifiKey = "music.smartOffline.wifiOnly"
    static let limitKey = "music.smartOffline.limitGB"
    static let limitChoices = [1, 2, 5, 10, 20]

    private weak var hub: MusicHub?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let stateURL: URL
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var managed: Set<String>
    private(set) var running = false
    private(set) var lastRun: Date?

    init(hub: MusicHub, defaults: UserDefaults, directory: URL) {
        self.hub = hub
        self.defaults = defaults
        self.stateURL = directory.appendingPathComponent("smart-offline.json")
        let saved = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        managed = Set(saved)
    }

    var isOn: Bool { defaults.object(forKey: Self.onKey) as? Bool ?? false }          // off unless the person turns it on
    var wifiOnly: Bool { defaults.object(forKey: Self.wifiKey) as? Bool ?? true }
    var limitGB: Int { Self.limitChoices.contains(defaults.integer(forKey: Self.limitKey)) ? defaults.integer(forKey: Self.limitKey) : 2 }
    private var limitBytes: Int64 { Int64(limitGB) * 1_000_000_000 }

    func setOn(_ on: Bool) { defaults.set(on, forKey: Self.onKey); changed() }
    func setWifiOnly(_ on: Bool) { defaults.set(on, forKey: Self.wifiKey); changed() }
    func setLimitGB(_ gb: Int) { defaults.set(gb, forKey: Self.limitKey); changed() }

    /// Songs this feature saved that are still on the device, and their size.
    var savedCount: Int { hub?.downloads.items.filter { managed.contains($0.id) && $0.state == .done }.count ?? 0 }
    var savedBytes: Int64 { hub?.downloads.items.filter { managed.contains($0.id) && $0.state == .done }.reduce(0) { $0 + $1.bytes } ?? 0 }

    func start() {
        guard isOn, loop == nil else { return }
        loop = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(90))      // never at the moment the app opens
            while !Task.isCancelled {
                await self?.runOnce()
                try? await Task.sleep(for: .seconds(30 * 60))
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil }

    private func changed() {
        stop()
        if isOn { start() }
    }

    /// Removes every song Smart offline saved (the person's own downloads stay).
    func removeSaved() {
        guard let hub else { return }
        for id in managed { hub.downloads.remove(id) }
        managed.removeAll(); persist()
    }

    private static func isFailed(_ s: MusicDownloadItem.State) -> Bool { if case .failed = s { return true } else { return false } }

    private func persist() {
        if managed.isEmpty { try? FileManager.default.removeItem(at: stateURL); return }
        try? JSONEncoder().encode(Array(managed).sorted()).write(to: stateURL, options: .atomic)
    }

    /// One pass: tidy to the limit, then queue what is most wanted, a few at a time.
    func runOnce() async {
        guard isOn, !running, let hub, !hub.gated else { return }
        if wifiOnly, MusicMotionLink.shared.isMetered { return }
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return }
        if let free = MusicDownloads.availableBytes(URL(fileURLWithPath: NSHomeDirectory())), free < 1_000_000_000 { return }
        running = true; defer { running = false; lastRun = Date() }

        let now = Date()
        let ranked = MusicSmartOfflinePlan.wanted(liked: hub.library.liked, history: hub.library.history, now: now, isBlocked: { hub.library.isBlacklisted($0) })
        let score = Dictionary(ranked.map { ($0.track.uid, $0.score) }, uniquingKeysWith: { a, _ in a })
        let items = hub.downloads.items
        // Songs that were saved and since removed by the person are no longer ours.
        managed = managed.filter { id in items.contains { $0.id == id } }

        let mine = items.filter { managed.contains($0.id) }
        let evict = MusicSmartOfflinePlan.evictions(managed: mine.filter { $0.state == .done }.map { ($0.id, $0.bytes, score[$0.id] ?? 0) }, limit: limitBytes)
        for id in evict { hub.downloads.remove(id); managed.remove(id) }

        let used = mine.filter { !evict.contains($0.id) }.reduce(Int64(0)) { $0 + ($1.state == .done ? $1.bytes : 0) }
        let waiting = mine.filter { $0.state != .done && !Self.isFailed($0.state) }.count
        var room = min(MusicSmartOfflinePlan.room(limit: limitBytes, used: used, queued: waiting), 8 - waiting)
        let roomAtStart = room
        for (t, _) in ranked where room > 0 {
            if items.contains(where: { $0.id == t.uid }) { continue }       // already saved or on its way, by the person or by us
            hub.downloads.enqueue(t); managed.insert(t.uid); room -= 1
        }
        persist()
        if roomAtStart - room >= 3 { hub.notices.smartOfflineStarted(count: roomAtStart - room) }
    }
}
