import Foundation

/// The app's one network watch for Music: started the first time an error view needs it, and nothing before.
@MainActor
enum MusicNetwork {
    static let watch: NetworkWatch = { let w = NetworkWatch(); w.start(); return w }()
}
