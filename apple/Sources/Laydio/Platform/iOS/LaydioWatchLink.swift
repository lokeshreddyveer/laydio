#if os(iOS) && canImport(WatchConnectivity)
import Foundation
import WatchConnectivity

/// The iPhone's side of the Apple Watch app: it sends what is playing (with a small cover and the Quick Play list) and carries out the watch's buttons.
/// The Watch app only ever asks for the same few commands the lock screen has.
@MainActor
final class LaydioWatchLink: NSObject, WCSessionDelegate {
    static let shared = LaydioWatchLink()
    private var session: WCSession?

    func start(hub: MusicHub) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        s.delegate = self
        s.activate()
        session = s
    }

    func push(_ snap: LaydioNowPlayingSnapshot, artwork: Data?, quick: [LaydioQuickItem]) {
        guard let s = session, s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        var context: [String: Any] = [:]
        if let np = try? JSONEncoder().encode(snap) { context["np"] = np }
        if let q = try? JSONEncoder().encode(quick) { context["quick"] = q }
        if let artwork, artwork.count < 40_000 { context["art"] = artwork }
        try? s.updateApplicationContext(context)
        if s.isReachable, let np = context["np"] { s.sendMessage(["np": np], replyHandler: nil, errorHandler: nil) }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    /// A button on the watch: play or pause, next, previous, like, or a Quick Play item.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let cmd = message["cmd"] as? String
        let arg = message["arg"] as? String
        replyHandler(["ok": cmd != nil])
        guard let cmd else { return }
        Task { @MainActor in
            let name: String
            switch cmd {
            case "liked": name = "playLiked"
            case "shuffleLiked": name = "playLikedShuffled"
            case "playlist": name = "playPlaylist"
            default: name = cmd
            }
            MusicAutomation.perform(MusicCommandCall(name: name, argument: arg), from: .palette)
        }
    }
}
#endif
