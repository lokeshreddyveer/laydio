import Foundation
import Observation
import AVFoundation
#if canImport(ShazamKit)
import ShazamKit
#endif

/// "What song is this?": listens through the microphone for a few seconds and asks Apple's Shazam catalogue. Only when the person starts it; the microphone is released as soon as there is
/// an answer, a cancel or a failure. The audio is matched by Apple's ShazamKit as a signature (not a recording); Laydio keeps nothing. Shared by Mac, iPhone and iPad.
@MainActor @Observable
final class MusicSongFinder {
    static let shared = MusicSongFinder()

    struct Found: Equatable {
        var title: String
        var artist: String
        var artworkURL: URL?
        var appleMusicURL: URL?
    }

    enum Phase: Equatable {
        case idle, listening
        case found(Found)
        case notFound
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    /// The sheet is showing.
    var isPresented = false

    @ObservationIgnored private var task: Task<Void, Never>?
    #if canImport(ShazamKit)
    @ObservationIgnored private var session: SHManagedSession?
    #endif

    /// Opens the sheet and starts listening (the Identify chip, Siri, Shortcuts).
    func requestStart() {
        isPresented = true
        start()
    }

    func start() {
        guard phase != .listening else { return }
        phase = .listening
        // Laydio's own music would only be matched against itself: it pauses while the microphone listens.
        MusicHub.shared.player.pause()
        task?.cancel()
        task = Task { @MainActor [weak self] in await self?.listen() }
    }

    /// Stops listening and releases the microphone.
    func stop() {
        task?.cancel(); task = nil
        #if canImport(ShazamKit)
        session?.cancel(); session = nil
        #endif
        restoreAudioSession()
        if phase == .listening { phase = .idle }
    }

    func close() {
        stop()
        isPresented = false
        phase = .idle
    }

    private func listen() async {
        guard await Self.micAllowed() else {
            if !Task.isCancelled { phase = .failed(Localized.string("Allow microphone access for Laydio in Settings to identify songs.")) }
            return
        }
        // The permission prompt can sit open while the person closes the sheet: nothing may start listening after that.
        guard !Task.isCancelled, phase == .listening else { return }
        #if canImport(ShazamKit)
        prepareAudioSession()
        let s = SHManagedSession()
        session = s
        let result = await s.result()
        session = nil
        restoreAudioSession()
        guard !Task.isCancelled, phase == .listening else { return }
        switch result {
        case .match(let match):
            if let item = match.mediaItems.first, let title = item.title {
                phase = .found(Found(title: title, artist: item.artist ?? "", artworkURL: item.artworkURL, appleMusicURL: item.appleMusicURL))
            } else { phase = .notFound }
        case .noMatch: phase = .notFound
        case .error(let error, _):
            MusicDebugLog.log("songfinder", "failed: \(error.localizedDescription) | \((error as NSError).userInfo) | reason: \((error as NSError).localizedFailureReason ?? "-") | underlying: \(((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError).map { "\($0.domain) \($0.code) \($0.localizedDescription)" } ?? "-")")
            let ns = error as NSError
            phase = .failed(Localized.string("Could not identify the song right now. Check your connection and try again.") + " (\(ns.domain) \(ns.code))")
        }
        #else
        phase = .failed(Localized.string("Song identification is not available here."))
        #endif
    }

    /// Plays what was found, from the person's own library if it is there, else from the browsing source.
    func play(_ f: Found) {
        let words = f.artist.isEmpty ? f.title : f.title + " " + f.artist
        close()
        Task { @MainActor in await MusicVoice.playSong(words, hub: .shared) }
    }

    private static func micAllowed() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        return await AVCaptureDevice.requestAccess(for: .audio)
        #endif
    }

    private func prepareAudioSession() {
        #if os(iOS)
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? s.setActive(true)
        #endif
    }

    private func restoreAudioSession() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        #endif
    }
}
