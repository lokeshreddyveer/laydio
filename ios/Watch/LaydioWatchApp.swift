import SwiftUI
import WatchConnectivity
import Observation

@main
struct LaydioWatchApp: App {
    @State private var model = WatchModel.shared
    var body: some Scene {
        WindowGroup {
            TabView {
                NowPlayingPage(model: model)
                QuickPlayPage(model: model)
            }
            .tabViewStyle(.verticalPage)
            .tint(Color(red: 0.96, green: 0.36, blue: 0.30))
        }
    }
}

/// What the watch knows: the iPhone's now-playing picture and Quick Play list, and a way to press its buttons. The phone does the playing.
@MainActor @Observable
final class WatchModel: NSObject, WCSessionDelegate {
    static let shared = WatchModel()

    private(set) var song = LaydioNowPlayingSnapshot.empty
    private(set) var artwork: Data?
    private(set) var quick: [LaydioQuickItem] = []
    private(set) var reachable = false

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ cmd: String, _ arg: String? = nil) {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        var m: [String: Any] = ["cmd": cmd]
        if let arg { m["arg"] = arg }
        WCSession.default.sendMessage(m, replyHandler: nil, errorHandler: nil)
        // The picture updates as soon as the phone answers; the play state is flipped here at once so the button feels immediate.
        if cmd == "playPause" { song.isPlaying.toggle(); song.position = song.livePosition(); song.stamp = Date().timeIntervalSince1970 }
    }

    /// The three pieces a message may carry, as plain data (safe to hand to the main actor).
    struct Parts: Sendable {
        var np: Data?, quick: Data?, art: Data?
        init(_ c: [String: Any]) { np = c["np"] as? Data; quick = c["quick"] as? Data; art = c["art"] as? Data }
    }

    private func apply(_ c: Parts) {
        if let d = c.np, let s = try? JSONDecoder().decode(LaydioNowPlayingSnapshot.self, from: d) { song = s }
        if let d = c.quick, let q = try? JSONDecoder().decode([LaydioQuickItem].self, from: d) { quick = q }
        if let a = c.art { artwork = a }
        if !song.hasTrack { artwork = nil }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let parts = Parts(session.receivedApplicationContext)
        let reach = session.isReachable
        Task { @MainActor in self.apply(parts); self.reachable = reach }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let parts = Parts(applicationContext)
        Task { @MainActor in self.apply(parts) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let parts = Parts(message)
        Task { @MainActor in self.apply(parts) }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reach = session.isReachable
        Task { @MainActor in self.reachable = reach }
    }
}

struct NowPlayingPage: View {
    let model: WatchModel

    var body: some View {
        let s = model.song
        VStack(spacing: 6) {
            if s.hasTrack {
                HStack(spacing: 8) {
                    Group {
                        if let d = model.artwork, let img = UIImage(data: d) { Image(uiImage: img).resizable().scaledToFill() }
                        else { Color.white.opacity(0.12) }
                    }
                    .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(.footnote.weight(.semibold)).lineLimit(2)
                        Text(s.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    ProgressView(value: s.duration > 0 ? min(s.livePosition(at: ctx.date), s.duration) : 0, total: max(s.duration, 1))
                }
                HStack(spacing: 14) {
                    Button { model.send("previous") } label: { Image(systemName: "backward.fill") }
                    Button { model.send("playPause") } label: { Image(systemName: s.isPlaying ? "pause.fill" : "play.fill").font(.title3) }
                    Button { model.send("next") } label: { Image(systemName: "forward.fill") }
                }
                .buttonStyle(.plain)
                Button { model.send("like") } label: { Label(s.liked ? "Liked" : "Like", systemImage: s.liked ? "heart.fill" : "heart") }
                    .font(.caption2).buttonStyle(.plain)
            } else {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
                Text(model.reachable ? "Nothing is playing" : "Open Laydio on your iPhone").font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
    }
}

struct QuickPlayPage: View {
    let model: WatchModel

    private func symbol(_ k: LaydioQuickItem.Kind) -> String {
        switch k { case .liked: "heart.fill"; case .shuffleLiked: "shuffle"; case .playlist: "music.note.list"; case .radio: "dot.radiowaves.left.and.right" }
    }

    var body: some View {
        List {
            if model.quick.isEmpty {
                Text("Like songs or make a playlist on your iPhone to play them from here.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(model.quick) { item in
                Button { model.send(item.kind.rawValue, item.ident.isEmpty ? nil : item.ident) } label: { Label(item.title, systemImage: symbol(item.kind)) }
            }
        }
        .navigationTitle("Play")
    }
}
