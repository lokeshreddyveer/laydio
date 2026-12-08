import Foundation

/// What a platform's audio output must provide. The engine owns the queue, shuffle, autoplay and what plays next; the platform only plays one stream at a time.
/// Android implements it with Media3 (ExoPlayer), Windows with Windows.Media.Playback.MediaPlayer. Calls arrive on the main actor.
@MainActor protocol PlaybackEngine: AnyObject {
    /// Starts the stream at `url` (with request `headers`) at `position` seconds.
    func load(url: URL, headers: [String: String], position: Double, autoplay: Bool)
    func play()
    func pause()
    func stop()
    func seek(to seconds: Double)
    var isPlaying: Bool { get }
    var position: Double { get }
    var duration: Double { get }
    var volume: Float { get set }
    var rate: Float { get set }
    /// The engine reports back through these.
    var onEnded: (() -> Void)? { get set }
    var onFailed: ((String) -> Void)? { get set }
    var onBuffering: ((Bool) -> Void)? { get set }
}
