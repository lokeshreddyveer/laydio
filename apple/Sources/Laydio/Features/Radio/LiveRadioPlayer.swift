import Foundation
import AVFoundation
import MediaPlayer
import Observation

// Live radio's own player. It never touches the music player or the podcast player: the three only take the audio from each other through `AudioOwnership`.
// A live stream has no length, no position and no seeking; nothing here pretends otherwise.

/// What the engine reports. The player turns these into its state.
enum LiveRadioEngineEvent: Equatable, Sendable {
    case playing
    case buffering
    case failed
    /// The stream ended (for a live station this means it dropped).
    case ended
    /// The song or programme on air, from the stream's own metadata; nil when the stream stopped sending one.
    case title(String?)
}

@MainActor protocol LiveRadioEngine: AnyObject {
    var onEvent: ((LiveRadioEngineEvent) -> Void)? { get set }
    func load(_ url: URL)
    func play()
    func stop()
    func setVolume(_ v: Float)
}

/// AVPlayer for a live stream: timeControlStatus for playing and waiting, item status and the failure notification for errors, timed metadata for the title on air.
@MainActor final class AVLiveRadioEngine: NSObject, LiveRadioEngine, AVPlayerItemMetadataOutputPushDelegate {
    private let player = AVPlayer()
    private var control: NSKeyValueObservation?
    private var status: NSKeyValueObservation?
    private var tokens: [NSObjectProtocol] = []
    private var item: AVPlayerItem?
    /// Counts loaded items, so an event queued for an item that was since replaced or stopped is dropped.
    private var generation = 0
    var onEvent: ((LiveRadioEngineEvent) -> Void)?

    override init() {
        super.init()
        player.automaticallyWaitsToMinimizeStalling = true
        control = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            let s = p.timeControlStatus
            Task { @MainActor [weak self] in
                // A status that is no longer the player's own (it changed again, or the player was stopped meanwhile) is old news.
                guard let self, self.player.timeControlStatus == s else { return }
                switch s {
                case .playing: self.onEvent?(.playing)
                case .waitingToPlayAtSpecifiedRate: self.onEvent?(.buffering)
                default: break
                }
            }
        }
    }

    func load(_ url: URL) {
        clearItem()
        generation += 1
        let mine = generation
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 8
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(self, queue: .main)
        item.add(output)
        status = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard it.status == .failed else { return }
            Task { @MainActor [weak self] in if self?.generation == mine { self?.onEvent?(.failed) } }
        }
        let nc = NotificationCenter.default
        tokens.append(nc.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.generation == mine { self?.onEvent?(.failed) } }
        })
        tokens.append(nc.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.generation == mine { self?.onEvent?(.ended) } }
        })
        self.item = item
        player.replaceCurrentItem(with: item)
    }

    func play() { player.play() }
    func stop() { generation += 1; player.pause(); clearItem(); player.replaceCurrentItem(with: nil) }
    func setVolume(_ v: Float) { player.volume = v }

    private func clearItem() {
        for t in tokens { NotificationCenter.default.removeObserver(t) }
        tokens = []; status = nil; item = nil
    }

    nonisolated func metadataOutput(_ output: AVPlayerItemMetadataOutput, didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup], from track: AVPlayerItemTrack?) {
        let items = groups.flatMap(\.items)
        let title = items.first { $0.commonKey == .commonKeyTitle || $0.identifier?.rawValue.lowercased().contains("streamtitle") == true }
        // Timed metadata arrives already loaded; the synchronous read is correct here (the async `load` would hand a non-Sendable item across actors).
        let text = title?.stringValue
        Task { @MainActor [weak self] in self?.onEvent?(.title(text)) }
    }
}

/// Where live playback is.
enum LiveRadioState: Equatable, Sendable {
    case idle
    case connecting
    case playing
    case buffering
    /// Trying again after a drop: attempt n of `LiveRadioPlayer.retryDelays.count`.
    case reconnecting(Int)
    /// Every attempt failed: said plainly, with Try Again. Never a silent switch to another station.
    case unavailable
    /// Stopped by the person (or an interruption); the station stays selected.
    case stopped

    var isActive: Bool { switch self { case .connecting, .playing, .buffering, .reconnecting: true; default: false } }
}

/// The title on air, cleaned: nothing when it is empty, only the station's own name, an address or a placeholder.
enum LiveRadioTitle {
    static func clean(_ raw: String?, station: String) -> String? {
        guard var t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        if t.hasPrefix("StreamTitle=") { t = String(t.dropFirst("StreamTitle=".count)).trimmingCharacters(in: CharacterSet(charactersIn: "'\";")) }
        let lower = t.lowercased()
        if lower == station.lowercased() || lower.hasPrefix("http") || lower.contains("www.") { return nil }
        if ["-", "unknown", "n/a", "na", "live", "advert", "advertisement", "-  -"].contains(lower) { return nil }
        if t.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).isEmpty { return nil }
        return String(t.prefix(200))
    }
}

@MainActor @Observable final class LiveRadioPlayer {
    /// Waits between reconnect attempts. Five attempts, then "unavailable".
    static let retryDelays: [TimeInterval] = [1, 2, 4, 8, 15]
    /// How long connecting (or a stall) may take before it counts as a failure.
    static let connectTimeout: TimeInterval = 20

    let library: LiveRadioLibrary
    @ObservationIgnored private let engine: LiveRadioEngine
    private(set) var station: LiveStation?
    private(set) var state = LiveRadioState.idle
    /// The song or programme on air, kept apart from the station's identity.
    private(set) var nowTitle: String?
    private(set) var sleepDeadline: Date?
    var volume: Float = 1 { didSet { engine.setVolume(volume) } }

    @ObservationIgnored var claimAudio: () -> Void = { AudioOwnership.shared.claim(.liveRadio, reason: .livePlay) }
    @ObservationIgnored var releaseAudio: () -> Void = { AudioOwnership.shared.release(.liveRadio, reason: .stopped) }
    /// Told after every change that the system's Now Playing shows (station, state, title).
    @ObservationIgnored var changed: () -> Void = {}
    /// The directory's popularity count, once per start (best effort).
    @ObservationIgnored var countClick: (String) -> Void = { id in Task { await LiveRadioDirectory.shared.countClick(id) } }
    @ObservationIgnored var sleepFor: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64(max(0, $0) * 1_000_000_000)) }
    @ObservationIgnored private var wantsPlay = false
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var listenTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var listened = false
    #if os(iOS)
    @ObservationIgnored private var sessionTokens: [NSObjectProtocol] = []
    @ObservationIgnored private var interrupted = false
    #endif

    init(library: LiveRadioLibrary, engine: LiveRadioEngine? = nil) {
        self.library = library
        self.engine = engine ?? AVLiveRadioEngine()
        self.engine.onEvent = { [weak self] e in self?.handle(e) }
        #if os(iOS)
        if engine == nil { observeSession() }
        #endif
    }

    /// Playing, or trying to (connecting, buffering, reconnecting): the play button shows Stop.
    var isPlaying: Bool { state.isActive }

    // MARK: commands

    func play(_ s: LiveStation) {
        cancelTasks()
        if station?.id != s.id { nowTitle = nil }
        station = s; wantsPlay = true; attempt = 0; listened = false
        library.recordStart(s)
        countClick(s.id)
        connect(.connecting)
    }

    /// Stops the stream (a live station resumes at the live edge, never from where it stopped). No reconnect follows a stop.
    func stop() {
        wantsPlay = false
        cancelTasks()
        engine.stop()
        if station != nil { state = .stopped }
        changed()
    }

    func resume() { if let s = station { play(s) } }
    func toggle() { isPlaying ? stop() : resume() }

    /// Clears the station: nothing is shown or published any more.
    func close() {
        stop()
        station = nil; nowTitle = nil; state = .idle
        setSleep(minutes: nil)
        releaseAudio()
        changed()
    }

    // MARK: sleep

    /// Stops this station after `minutes` (nil turns the timer off). One sleeping task, no polling.
    func setSleep(minutes: Int?) {
        sleepTask?.cancel(); sleepTask = nil
        guard let m = minutes, m > 0 else { sleepDeadline = nil; return }
        let seconds = TimeInterval(m) * 60
        sleepDeadline = Date().addingTimeInterval(seconds)
        let wait = sleepFor
        sleepTask = Task { [weak self] in
            do { try await wait(seconds) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.sleepDeadline = nil
            self.stop()
        }
    }

    // MARK: connection

    private func connect(_ s: LiveRadioState) {
        guard let st = station else { return }
        claimAudio()
        state = s
        engine.load(st.stream)
        engine.setVolume(volume)
        engine.play()
        armWatchdog()
        changed()
    }

    private func handle(_ e: LiveRadioEngineEvent) {
        guard station != nil else { return }
        switch e {
        case .playing:
            guard wantsPlay else { return }
            watchdog?.cancel(); watchdog = nil
            attempt = 0
            if state != .playing { state = .playing; changed() }
            startListenClock()
        case .buffering:
            guard wantsPlay, state == .playing else { return }
            state = .buffering; armWatchdog(); changed()
        case .failed, .ended:
            failed()
        case .title(let t):
            let clean = LiveRadioTitle.clean(t, station: station?.name ?? "")
            if clean != nowTitle { nowTitle = clean; changed() }
        }
    }

    /// A drop or a failed connection: try again after the next delay; after the last, say the station is unavailable. Never after a manual stop.
    private func failed() {
        watchdog?.cancel(); watchdog = nil
        guard wantsPlay, let s = station else { return }
        engine.stop()
        guard attempt < Self.retryDelays.count else {
            state = .unavailable; wantsPlay = false
            library.noteFailure(s.id)
            changed()
            return
        }
        let delay = Self.retryDelays[attempt]
        attempt += 1
        state = .reconnecting(attempt); changed()
        let wait = sleepFor, id = s.id
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            do { try await wait(delay) } catch { return }
            guard let self, !Task.isCancelled, self.wantsPlay, self.station?.id == id else { return }
            self.connect(.reconnecting(self.attempt))
        }
    }

    private func armWatchdog() {
        watchdog?.cancel()
        let wait = sleepFor
        watchdog = Task { [weak self] in
            do { try await wait(Self.connectTimeout) } catch { return }
            guard let self, !Task.isCancelled, self.wantsPlay, self.state != .playing else { return }
            self.failed()
        }
    }

    /// After 30 seconds of real playing, the station counts as listened to (taste, play counts). Once per start.
    private func startListenClock() {
        guard !listened, listenTask == nil, let s = station else { return }
        let wait = sleepFor
        listenTask = Task { [weak self] in
            do { try await wait(LiveRadioLibrary.listenThreshold) } catch { return }
            guard let self, !Task.isCancelled, self.station?.id == s.id, self.state == .playing || self.state == .buffering else { self?.listenTask = nil; return }
            self.listened = true; self.listenTask = nil
            self.library.recordListen(s)
        }
    }

    private func cancelTasks() {
        retryTask?.cancel(); retryTask = nil
        watchdog?.cancel(); watchdog = nil
        listenTask?.cancel(); listenTask = nil
    }

    /// Another source took the audio: stop (no reconnect).
    func yield() { if wantsPlay || state.isActive { stop() } }

    // MARK: interruptions and routes (iOS)

    #if os(iOS)
    private func observeSession() {
        let nc = NotificationCenter.default, session = AVAudioSession.sharedInstance()
        sessionTokens.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] n in
            let type = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let opts = (n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            MainActor.assumeIsolated { self?.interruption(type, shouldResume: opts.contains(.shouldResume)) }
        })
        sessionTokens.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] n in
            let reason = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            // Headphones or a Bluetooth device went away: stop, as every audio app does, instead of playing from the speaker.
            if reason == .oldDeviceUnavailable { MainActor.assumeIsolated { self?.stop() } }
        })
    }

    private func interruption(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began?:
            guard wantsPlay else { return }
            interrupted = true
            stop()
        case .ended?:
            // A call or an alarm ended: come back only when the system says so and this station was playing.
            if interrupted, shouldResume, AudioOwnership.shared.owner == .liveRadio || AudioOwnership.shared.owner == nil { resume() }
            interrupted = false
        default: break
        }
    }
    #endif
}

/// Live radio's side of the media keys, the lock screen and Control Centre: play, pause and toggle only (no seeking, no skipping), published as a live stream.
@MainActor final class LiveRadioRemote: RemoteCommandHandling {
    private weak var player: LiveRadioPlayer?
    private let router: MediaCommandRouter
    private let artwork: ArtworkService?
    private var artworkFor: URL?
    private var artworkItem: MPMediaItemArtwork?

    init(player: LiveRadioPlayer, artwork: ArtworkService?, router: MediaCommandRouter = .shared) {
        self.player = player; self.artwork = artwork; self.router = router
        router.register(self, for: .liveRadio)
        player.changed = { [weak self] in self?.publish() }
    }

    var remoteSupport: RemoteCommandSupport { player?.station == nil ? .none : .basic }

    func remoteOwnershipChanged(isOwner: Bool) { if isOwner { publish() } }

    func handleRemote(_ event: RemoteCommandEvent) -> RemoteCommandResult {
        guard let p = player, p.station != nil else { return .noActionable }
        switch event.kind {
        case .play: p.resume()
        case .pause: p.stop()
        case .toggle: p.toggle()
        default: return .noActionable
        }
        return .success
    }

    func publish() {
        router.supportChanged(for: .liveRadio)
        guard let p = player, let s = p.station else { router.ownerStopped(.liveRadio); return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: p.nowTitle ?? s.name,
            MPMediaItemPropertyArtist: p.nowTitle == nil ? LiveRadioRules.facts(s) : s.name,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: p.state == .playing ? 1.0 : 0.0,
        ]
        if artworkFor == s.favicon, let artworkItem { info[MPMediaItemPropertyArtwork] = artworkItem }
        router.publish(info, playing: p.state == .playing, from: .liveRadio)
        if artworkFor != s.favicon { loadArtwork(s.favicon) }
    }

    private func loadArtwork(_ url: URL?) {
        artworkFor = url; artworkItem = nil
        guard let url, let artwork else { return }
        Task { [weak self] in
            guard let image = await artwork.image(url.absoluteString, kind: .poster) else { return }
            let item = NowPlayingService.makeArtwork(image)
            await MainActor.run {
                guard let self, self.artworkFor == url else { return }
                self.artworkItem = item
                self.publish()
            }
        }
    }
}

/// A list that loads.
enum LiveLoad<T: Equatable>: Equatable { case idle, loading, loaded(T), failed }

/// Everything the Radio screens read: the directory's shelves, the person's stations and the one live player. Survives tab switches.
@MainActor @Observable final class LiveRadioHub {
    static let shared = LiveRadioHub()

    let directory: LiveRadioDirectory
    let library: LiveRadioLibrary
    let player: LiveRadioPlayer
    private(set) var shelves: [LiveRadioQuery: LiveLoad<[LiveStation]>] = [:]
    private(set) var facets: [LiveFacetKind: LiveLoad<[LiveFacet]>] = [:]
    /// The Live Now Playing screen is open.
    var expanded = false
    @ObservationIgnored private var tasks: [LiveRadioQuery: Task<Void, Never>] = [:]
    @ObservationIgnored private var remote: LiveRadioRemote?
    @ObservationIgnored private var attached = false

    init(directory: LiveRadioDirectory = .shared, library: LiveRadioLibrary? = nil, player: LiveRadioPlayer? = nil) {
        self.directory = directory
        let lib = library ?? LiveRadioLibrary()
        self.library = lib
        self.player = player ?? LiveRadioPlayer(library: lib)
    }

    /// Joins the app's audio: another source taking the audio stops live radio; the media keys reach it while it owns the audio.
    func attach(artwork: ArtworkService?, ownership: AudioOwnership = .shared) {
        guard !attached else { return }
        attached = true
        let p = player
        ownership.register(ClosureAudioParticipant(.liveRadio, isPlaying: { p.isPlaying }, pause: { p.yield() }))
        p.claimAudio = { [weak ownership] in _ = ownership?.claim(.liveRadio, reason: .livePlay) }
        p.releaseAudio = { [weak ownership] in _ = ownership?.release(.liveRadio, reason: .stopped) }
        remote = LiveRadioRemote(player: p, artwork: artwork)
    }

    func play(_ s: LiveStation) { player.play(s) }

    // MARK: shelves

    func list(_ q: LiveRadioQuery) -> LiveLoad<[LiveStation]> { shelves[q] ?? .idle }

    func load(_ q: LiveRadioQuery, retry: Bool = false) {
        if !retry, let l = shelves[q], l != .failed { return }
        shelves[q] = .loading
        tasks[q]?.cancel()
        tasks[q] = Task { [directory] in
            do {
                var list = try await directory.stations(q)
                if case .language(let name) = q, let code = LiveRadioRules.languageCodes[name] { list = LiveRadioRules.declaring(code, list) }
                guard !Task.isCancelled else { return }
                shelves[q] = .loaded(list)
            } catch {
                guard !Task.isCancelled else { return }
                shelves[q] = .failed
            }
            tasks[q] = nil
        }
    }

    func loadFacets(_ kind: LiveFacetKind) {
        if case .loaded? = facets[kind] { return }
        if case .loading? = facets[kind] { return }
        facets[kind] = .loading
        Task { [directory] in
            let r = try? await directory.facets(kind)
            facets[kind] = r.map { .loaded($0) } ?? .failed
        }
    }

    /// The directory's lower-case English name for a language code ("te" → "telugu").
    static func directoryName(_ code: String) -> String { (Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code).lowercased() }

    /// Everything the shelves the person can see hold, ranked by their taste, favourites and recents left out (they have their own rows). Nothing loads here.
    func recommended(region: String?, limit: Int = 20) -> [LiveStation] {
        var pool: [String: LiveStation] = [:]
        for (_, l) in shelves { if case .loaded(let list) = l { for s in list { pool[s.id] = s } } }
        let mine = Set(library.favourites.map(\.id))
        let ranked = LiveRadioRules.ranked(pool.values.filter { !mine.contains($0.id) }, taste: library.taste(region: region))
        return Array(ranked.prefix(limit))
    }
}
