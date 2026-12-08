import Foundation

/// The resolver the film layer writes into once the metadata layer is installed (nil before, so the film page behaves exactly as it did).
final class MusicFilmGraphLink: @unchecked Sendable {
    static let shared = MusicFilmGraphLink()
    private let lock = NSLock()
    private var _resolver: MusicEntityResolver?
    var resolver: MusicEntityResolver? { get { lock.withLock { _resolver } } set { lock.withLock { _resolver = newValue } } }
}
