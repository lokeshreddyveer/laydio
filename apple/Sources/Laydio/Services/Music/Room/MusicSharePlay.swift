import Foundation
import Observation
#if canImport(GroupActivities)
import GroupActivities
#endif

/// What goes between the people on a SharePlay call: the song, the queue after it, and whether it plays. Each device then plays the music itself from its own sources, so nobody
/// streams anyone else's audio. A queue is cut to a few songs and loses its pictures, to stay well under the size one message may have.
struct MusicSharePlayState: Codable, Sendable {
    var sender: String
    var stamp: Double
    var trackUID: String
    var isPlaying: Bool
    var position: Double
    var snapshot: MusicQueue.Snapshot

    static let maxTracks = 30

    /// The smallest honest copy of the queue: the song playing and the ones that follow it, without pictures or credits.
    static func trimmed(_ s: MusicQueue.Snapshot) -> MusicQueue.Snapshot {
        var s = s
        let start = max(0, s.index ?? 0)
        func lean(_ t: MusicTrack) -> MusicTrack { var t = t; t.thumbnails = []; t.creditBundle = nil; t.album?.thumbnails = []; return t }
        // The live queue keeps its songs in `rows`; `tracks` is only filled by files an older build wrote.
        if let rows = s.rows, !rows.isEmpty {
            s.rows = Array(rows.dropFirst(start).prefix(maxTracks)).map { r in var r = r; r.track = lean(r.track); return r }
        } else {
            s.tracks = Array(s.tracks.dropFirst(start).prefix(maxTracks)).map(lean)
            s.rows = nil
        }
        s.index = 0
        s.preShuffle = nil; s.autoIndices = nil
        return s
    }

    /// Where the song should be now, for a device that gets this message `now`.
    func place(now: Double = Date().timeIntervalSince1970) -> Double { isPlaying ? position + max(0, now - stamp) : position }
}

#if canImport(GroupActivities)
/// The SharePlay activity: listening together in Laydio.
struct LaydioListenTogether: GroupActivity {
    static let activityIdentifier = "com.laydio.music.listen-together"
    var metadata: GroupActivityMetadata {
        var m = GroupActivityMetadata()
        m.title = "Listen together in Laydio"
        m.type = .generic
        return m
    }
}

/// SharePlay for Laydio. A call in FaceTime (or a person invited from the sheet) starts it; every person on the call then hears the same song at the same place, and
/// play, pause and skipping by anyone happen for everyone. Needs the Group Activities capability; without it nothing here starts.
@MainActor @Observable
final class MusicSharePlay {
    static let shared = MusicSharePlay()

    private(set) var isActive = false
    private(set) var participantCount = 0

    @ObservationIgnored private var session: GroupSession<LaydioListenTogether>?
    @ObservationIgnored private var messenger: GroupSessionMessenger?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var listening = false
    @ObservationIgnored private var applying = false
    @ObservationIgnored private var lastSent = Date.distantPast
    @ObservationIgnored private var lastApplied: Double = 0
    @ObservationIgnored private var observing = false
    private let me = UUID().uuidString

    private var hub: MusicHub { .shared }

    /// Waits for a SharePlay session to start (this person's, or one they are invited to). Called once at launch.
    func listen() {
        guard !listening else { return }
        listening = true
        tasks.append(Task { @MainActor [weak self] in
            for await s in LaydioListenTogether.sessions() { self?.join(s) }
        })
    }

    /// Starts SharePlay from here: straight away during a FaceTime call, else the system sheet to choose people.
    func start() async {
        let activity = LaydioListenTogether()
        switch await activity.prepareForActivation() {
        case .activationPreferred: _ = try? await activity.activate()
        default: MusicToasts.shared.show(Localized.string("Start a FaceTime call, then choose SharePlay."))
        }
    }

    func leave() { session?.leave() }

    private func join(_ s: GroupSession<LaydioListenTogether>) {
        session?.leave()
        session = s
        let m = GroupSessionMessenger(session: s)
        messenger = m
        isActive = true
        s.join()
        tasks.append(Task { @MainActor [weak self] in
            for await (state, _) in m.messages(of: MusicSharePlayState.self) { self?.apply(state) }
        })
        tasks.append(Task { @MainActor [weak self] in
            for await participants in s.$activeParticipants.values {
                guard let self else { return }
                let grew = participants.count > self.participantCount
                self.participantCount = participants.count
                if grew { self.send(force: true) }      // someone joined: they get what is playing
            }
        })
        tasks.append(Task { @MainActor [weak self] in
            for await state in s.$state.values {
                if case .invalidated = state { self?.ended() }
            }
        })
        observe()
        send(force: true)
    }

    private func ended() {
        isActive = false; participantCount = 0
        session = nil; messenger = nil
        for t in tasks.dropFirst() { t.cancel() }
        tasks = Array(tasks.prefix(1))
        observing = false
    }

    /// Sends what plays here whenever the song or the play state changes here.
    private func observe() {
        guard !observing else { return }
        observing = true
        track()
    }

    private func track() {
        guard observing else { return }
        withObservationTracking {
            _ = hub.player.current?.uid
            _ = hub.player.isPlaying
        } onChange: { [weak self] in
            Task { @MainActor in self?.send(); self?.track() }
        }
    }

    private func send(force: Bool = false) {
        guard isActive, !applying, let messenger, let snap = hub.player.handoffSnapshot(), let t = hub.player.current else { return }
        guard force || Date().timeIntervalSince(lastSent) > 0.4 else { return }
        lastSent = Date()
        let state = MusicSharePlayState(sender: me, stamp: Date().timeIntervalSince1970, trackUID: t.uid, isPlaying: hub.player.isPlaying,
                                        position: hub.player.livePosition, snapshot: MusicSharePlayState.trimmed(snap))
        Task { try? await messenger.send(state) }
    }

    private func apply(_ s: MusicSharePlayState) {
        guard s.sender != me, s.stamp > lastApplied else { return }
        lastApplied = s.stamp
        applying = true
        defer { Task { @MainActor [weak self] in try? await Task.sleep(for: .milliseconds(800)); self?.applying = false } }
        let p = hub.player
        if p.current?.uid != s.trackUID {
            p.continueFromHandoff(s.snapshot, position: s.place())
            if !s.isPlaying { p.pause() }
            return
        }
        if s.isPlaying != p.isPlaying { s.isPlaying ? p.resume() : p.pause() }
        if abs(p.livePosition - s.place()) > 3 { p.seek(to: s.place()) }
    }
}
#endif
