import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Handoff between the person's devices: while music is loaded, this device offers to continue it (the Handoff icon on the other device's Dock or app
/// switcher). The offer itself is tiny; the queue and the place in it travel as one small file through the same iCloud Drive folder the library uses.
/// Shared by Mac, iPhone and iPad.
struct MusicHandoffState: Codable, Sendable {
    var device: String
    var stamp: Double
    var position: TimeInterval
    var isPlaying: Bool
    var snapshot: MusicQueue.Snapshot
    /// The last moment this device was actually playing. Older files lack it; then `stamp` stands in.
    var played: Double? = nil
}

/// "I took your queue": written by the device that picked up, read by the one that was playing, so it can pause instead of playing on in parallel.
struct MusicHandoffClaim: Codable, Sendable {
    var by: String
    var stamp: Double
}


@MainActor
final class MusicHandoff: NSObject {
    nonisolated static let activityType = "com.laydio.music.listening"
    /// A file or offer older than this is not offered (an hour-old queue is not what the person means to continue).
    static let maxAge: TimeInterval = 3600

    private weak var hub: MusicHub?
    private var activity: NSUserActivity?
    private var running = false
    private var lastFile = Date.distantPast
    private var lastPlayed: Double = 0
    private var wasPlaying = false
    private var activeSince: Double = 0
    private var offeredStamp: Double = 0
    private var handledClaim: Double = 0
    private var watcher: Task<Void, Never>?
    private var offerTask: Task<Void, Never>?
    private var activeObserver: NSObjectProtocol?

    init(hub: MusicHub) { self.hub = hub }

    nonisolated static func fileName(device: String) -> String { "handoff.\(device).json" }

    // MARK: offering

    func start() {
        guard !running, hub != nil else { return }
        running = true
        // What this device last played, read before anything below rewrites its own file.
        if let io = hub?.sync.io, let id = hub?.sync.deviceID,
           let data = io.readRaw(Self.fileName(device: id)), let mine = try? MusicJSONCoding.makeDecoder().decode(MusicHandoffState.self, from: data) {
            lastPlayed = mine.played ?? 0
        }
        track()
        watchClaims()
        observeActive()
        offerPickup()
    }

    func stop() {
        running = false
        activity?.invalidate(); activity = nil
        watcher?.cancel(); watcher = nil
        offerTask?.cancel(); offerTask = nil
        if let o = activeObserver { NotificationCenter.default.removeObserver(o); activeObserver = nil }
    }

    /// Follows the song and the play state; each change refreshes the offer.
    private func track() {
        guard running, let hub else { return }
        withObservationTracking {
            _ = hub.player.current?.uid
            _ = hub.player.isPlaying
        } onChange: { [weak self] in
            Task { @MainActor in self?.refresh(); self?.track() }
        }
        refresh()
    }

    /// A switch in settings changed: withdraw or restore the offer, and look for a pickup if that was just allowed.
    func settingsChanged() {
        guard running else { return }
        refresh()
        offerPickup()
    }

    private func refresh() {
        guard running, let hub else { return }
        // Handoff off: nothing is offered and no queue file is written, so other devices see nothing of what plays here.
        guard hub.isHandoffOn else { activity?.invalidate(); activity = nil; return }
        guard let t = hub.player.current, !hub.gated else { activity?.invalidate(); activity = nil; return }
        if activity == nil {
            let a = NSUserActivity(activityType: Self.activityType)
            a.isEligibleForHandoff = true
            activity = a
        }
        activity?.title = t.title
        let now = Date().timeIntervalSince1970
        if hub.player.isPlaying || wasPlaying { lastPlayed = now }
        if hub.player.isPlaying { activeSince = now }
        wasPlaying = hub.player.isPlaying
        activity?.userInfo = offerInfo(hub, t)
        activity?.becomeCurrent()
        writeFile(force: true)
    }

    /// The offer's small payload, set here on the main actor (the system's will-save callback runs on a background queue, so it is not used).
    private func offerInfo(_ hub: MusicHub, _ track: MusicTrack) -> [String: Any] {
        var info: [String: Any] = ["device": hub.sync.deviceID, "stamp": Date().timeIntervalSince1970, "position": hub.player.livePosition]
        // The song itself rides in the offer (small, no pictures) so the other device can start at once if the queue file has not arrived.
        var t = track
        t.thumbnails = []; t.creditBundle = nil; t.album?.thumbnails = []
        if let d = try? MusicJSONCoding.makeEncoder().encode(t), d.count < 3000 { info["track"] = d }
        return info
    }

    /// The latest queue and place, for the other device. At most every few seconds; the offer asks for a fresh one when it is taken.
    private func writeFile(force: Bool = false) {
        guard let hub, let io = hub.sync.io, let snap = hub.player.handoffSnapshot() else { return }
        guard force || Date().timeIntervalSince(lastFile) > 3 else { return }
        lastFile = Date()
        let state = MusicHandoffState(device: hub.sync.deviceID, stamp: Date().timeIntervalSince1970, position: snap.position, isPlaying: hub.player.isPlaying, snapshot: snap,
                                      played: hub.player.isPlaying ? Date().timeIntervalSince1970 : lastPlayed)
        let name = Self.fileName(device: state.device)
        Task.detached(priority: .utility) {
            if let data = try? MusicJSONCoding.makeEncoder().encode(state) { io.writeRaw(name, data) }
        }
    }

    // MARK: taking an offer

    /// The person picked this offer on another device: its queue and place arrive from the shared folder (waiting a few seconds for iCloud), and play carries on here.
    func receive(_ a: NSUserActivity) {
        guard let hub, hub.isSyncOn, hub.isHandoffOn, !hub.gated, let info = a.userInfo, let device = info["device"] as? String, device != hub.sync.deviceID else { return }
        let stamp = info["stamp"] as? Double ?? 0
        let place = info["position"] as? Double ?? 0
        let trackData = info["track"] as? Data
        MusicToasts.shared.show(Localized.string("Continuing from your other device…"))
        Task { @MainActor in
            let name = Self.fileName(device: device)
            for _ in 0..<20 {
                if let io = hub.sync.io,
                   let data = await Task.detached(priority: .utility, operation: { io.readRaw(name) }).value,
                   let state = try? MusicJSONCoding.makeDecoder().decode(MusicHandoffState.self, from: data),
                   state.stamp >= stamp - 2, Date().timeIntervalSince1970 - state.stamp < Self.maxAge {
                    self.take(state)
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
            // The queue file did not arrive: carry on with the song itself.
            if let trackData, let t = try? MusicJSONCoding.makeDecoder().decode(MusicTrack.self, from: trackData) {
                let snap = MusicQueue.Snapshot(tracks: [t], index: 0, shuffle: false, repeatMode: .off, position: place)
                hub.player.continueFromHandoff(snap, position: place)
            } else {
                MusicToasts.shared.show(Localized.string("Could not continue: the other device's queue did not arrive."))
            }
        }
    }

    // MARK: taking over

    /// Where to start: the saved place, plus the time that has passed if the other device was still playing.
    nonisolated static func resumePosition(_ state: MusicHandoffState, now: Double = Date().timeIntervalSince1970) -> TimeInterval {
        var pos = state.position
        if state.isPlaying { pos += max(0, now - state.stamp) }
        if let i = state.snapshot.index, state.snapshot.tracks.indices.contains(i), state.snapshot.tracks[i].durationMs > 0 {
            pos = min(pos, Double(state.snapshot.tracks[i].durationMs) / 1000 - 1)
        }
        return max(0, pos)
    }

    /// Plays the other device's queue here and tells that device to stop.
    private func take(_ state: MusicHandoffState) {
        guard let hub else { return }
        offeredStamp = max(offeredStamp, state.played ?? state.stamp)
        hub.player.continueFromHandoff(state.snapshot, position: Self.resumePosition(state))
        guard let io = hub.sync.io else { return }
        let claim = MusicHandoffClaim(by: hub.sync.deviceID, stamp: Date().timeIntervalSince1970)
        let name = Self.claimName(device: state.device)
        Task.detached(priority: .utility) {
            if let data = try? MusicJSONCoding.makeEncoder().encode(claim) { _ = io.writeRaw(name, data) }
        }
    }

    nonisolated static func claimName(device: String) -> String { "taken.\(device).json" }

    /// While this device plays: if another device has since taken the queue, pause here.
    private func watchClaims() {
        watcher?.cancel()
        watcher = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard let self, self.running, let hub = self.hub, hub.isHandoffOn, hub.player.isPlaying, let io = hub.sync.io else { continue }
                let name = Self.claimName(device: hub.sync.deviceID)
                let data = await Task.detached(priority: .utility) { io.readRaw(name) }.value
                guard let data, let claim = try? MusicJSONCoding.makeDecoder().decode(MusicHandoffClaim.self, from: data),
                      claim.by != hub.sync.deviceID, claim.stamp > self.handledClaim else { continue }
                self.handledClaim = claim.stamp
                // Only a claim made after this device last started something counts; the person may have pressed play here again since.
                guard claim.stamp > self.activeSince, Date().timeIntervalSince1970 - claim.stamp < 300 else { continue }
                hub.player.pause()
                MusicToasts.shared.show(Localized.string("Continued on your other device."))
            }
        }
    }

    // MARK: offering a pickup on open

    private func observeActive() {
        guard activeObserver == nil else { return }
        #if canImport(UIKit)
        let name = UIApplication.didBecomeActiveNotification
        #else
        let name = NSApplication.didBecomeActiveNotification
        #endif
        activeObserver = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.offerPickup() }
        }
    }

    /// If another device played more recently than this one and nothing is playing here, offers to continue its song (with a few retries while iCloud brings the file).
    private func offerPickup() {
        offerTask?.cancel()
        guard running, let hub, hub.isPickupPromptOn, !hub.gated, let io = hub.sync.io else { return }
        let me = hub.sync.deviceID
        offerTask = Task { @MainActor [weak self] in
            for _ in 0..<4 {
                guard let self, self.running, !Task.isCancelled else { return }
                if hub.player.isPlaying { return }
                let others = await Task.detached(priority: .utility) { Self.readOthers(io: io, me: me) }.value
                let now = Date().timeIntervalSince1970
                if let best = others.filter({ now - ($0.played ?? $0.stamp) < Self.maxAge && ($0.played ?? $0.stamp) > max(self.lastPlayed, self.offeredStamp) })
                    .max(by: { ($0.played ?? $0.stamp) < ($1.played ?? $1.stamp) }) {
                    self.offeredStamp = best.played ?? best.stamp
                    let title = best.snapshot.index.flatMap { best.snapshot.tracks.indices.contains($0) ? best.snapshot.tracks[$0].title : nil }
                    let text = title.map { String(format: Localized.string("Continue “%@” from your other device?"), $0) } ?? Localized.string("Continue from your other device?")
                    MusicToasts.shared.show(text, actionTitle: Localized.string("Continue")) { [weak self] in self?.take(best) }
                    return
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// The other devices' handoff files, as far as iCloud has them here.
    nonisolated static func readOthers(io: MusicSyncIO, me: String) -> [MusicHandoffState] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: io.folder.path)) ?? []
        var out = [MusicHandoffState]()
        for raw in names {
            var name = raw
            if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(".icloud".count)) }
            guard name.hasPrefix("handoff."), name.hasSuffix(".json"), name != fileName(device: me) else { continue }
            if let data = io.readRaw(name), let st = try? MusicJSONCoding.makeDecoder().decode(MusicHandoffState.self, from: data), st.device != me { out.append(st) }
        }
        return out
    }
}
