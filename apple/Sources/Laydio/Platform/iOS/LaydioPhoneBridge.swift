#if os(iOS)
import Foundation
import UIKit
import ActivityKit
import Observation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Tells the widgets, the Live Activity (lock screen and Dynamic Island) and the Apple Watch what is playing, and keeps the Quick Play list fresh. iPhone and iPad only.
/// Everything stays on the person's devices: the widgets read a file in the app's own App Group, the watch is told over the system's paired link.
@MainActor
final class LaydioPhoneBridge {
    static let shared = LaydioPhoneBridge()

    private var started = false
    private let activity = LaydioActivityBox()
    private var artworkKey = ""
    private var artwork: Data?
    private var lastReload = Date.distantPast
    private var lastQuickKey = ""

    func start(hub: MusicHub = .shared) {
        guard !started else { return }
        started = true
        activity.adoptExisting()
        LaydioWatchLink.shared.start(hub: hub)
        track(hub)
    }

    private func track(_ hub: MusicHub) {
        withObservationTracking {
            _ = hub.player.current?.uid
            _ = hub.player.isPlaying
            _ = hub.library.likedRevision
            _ = hub.library.playlistsRevision
        } onChange: { [weak self] in
            Task { @MainActor in self?.publish(hub); self?.track(hub) }
        }
        publish(hub)
    }

    private func publish(_ hub: MusicHub) {
        let p = hub.player
        let t = p.current
        let snap = LaydioNowPlayingSnapshot(
            hasTrack: t != nil, trackID: t?.uid ?? "", title: t?.title ?? "", artist: t?.artistLine ?? "", album: t?.album?.title ?? "",
            isPlaying: p.isPlaying, liked: t.map { hub.library.isLiked($0) } ?? false,
            position: p.livePosition, duration: p.duration, stamp: Date().timeIntervalSince1970)
        if let t, t.uid != artworkKey {
            artworkKey = t.uid; artwork = nil
            loadArtwork(for: t, hub: hub)
        } else if t == nil { artworkKey = ""; artwork = nil }
        write(snap, hub: hub)
    }

    private func write(_ snap: LaydioNowPlayingSnapshot, hub: MusicHub) {
        LaydioSharedStore.writeNowPlaying(snap, artwork: nil)
        let quick = quickItems(hub)
        let key = quick.map(\.id).joined(separator: "|")
        if key != lastQuickKey { lastQuickKey = key; LaydioSharedStore.writeQuick(quick) }
        reloadWidgets()
        updateActivity(snap)
        LaydioWatchLink.shared.push(snap, artwork: artwork, quick: quick)
    }

    private func quickItems(_ hub: MusicHub) -> [LaydioQuickItem] {
        var out: [LaydioQuickItem] = []
        if !hub.library.liked.isEmpty {
            out.append(LaydioQuickItem(kind: .shuffleLiked, title: Localized.string("Shuffle liked")))
            out.append(LaydioQuickItem(kind: .liked, title: Localized.string("Liked songs")))
        }
        for pl in hub.library.playlists.filter({ !$0.tracks.isEmpty }).prefix(6) {
            out.append(LaydioQuickItem(kind: .playlist, ident: pl.id.uuidString, title: pl.name))
        }
        return out
    }

    /// No disk cache: a signed cover address of one of the person's servers must not be kept in the app's shared URL cache.
    private nonisolated static let coverSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData; c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    /// A small cover for the widgets and the watch: fetched once per song, 300 pixels wide.
    private func loadArtwork(for t: MusicTrack, hub: MusicHub) {
        guard let s = t.thumbnails.best(minSide: 300) ?? t.album?.thumbnails.best(minSide: 300), let stored = URL(string: s) else { return }
        // A cover of one of the person's own servers is kept without its login; it is signed here for this one request.
        let url = stored.scheme == SubsonicCoverAddress.scheme ? (SubsonicServers.signedCover(stored) ?? stored) : stored
        let uid = t.uid
        Task { @MainActor [weak self] in
            let data = await Task.detached(priority: .utility) { () -> Data? in
                guard let (d, _) = try? await Self.coverSession.data(from: url), let img = UIImage(data: d) else { return nil }
                let side: CGFloat = 300
                let scale = min(1, side / max(img.size.width, img.size.height))
                let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
                let r = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
                return r.jpegData(withCompressionQuality: 0.75) { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
            }.value
            guard let self, self.artworkKey == uid, let data else { return }
            self.artwork = data
            if let u = LaydioSharedStore.artworkURL { try? data.write(to: u, options: .atomic) }
            self.reloadWidgets(force: true)
            self.publish(hub)
        }
    }

    private func reloadWidgets(force: Bool = false) {
        #if canImport(WidgetKit)
        guard force || Date().timeIntervalSince(lastReload) > 1 else { return }
        lastReload = Date()
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    // MARK: Live Activity

    private func updateActivity(_ s: LaydioNowPlayingSnapshot) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard s.hasTrack else { activity.end(); return }
        activity.show(LaydioPlayAttributes.ContentState(title: s.title, artist: s.artist, isPlaying: s.isPlaying, position: s.position, duration: s.duration, stamp: s.stamp),
                      startIfNeeded: s.isPlaying)
    }
}

/// Holds the one Live Activity. ActivityKit's type is not Sendable, so its calls live here, off the main actor, one at a time.
final class LaydioActivityBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Activity<LaydioPlayAttributes>?

    /// Keeps one activity that is already on the lock screen (from before a relaunch) and ends any extras.
    func adoptExisting() {
        lock.withLock {
            let all = Activity<LaydioPlayAttributes>.activities
            current = all.first
            for extra in all.dropFirst() { let h = Handle(a: extra); Task.detached { await h.a.end(nil, dismissalPolicy: .immediate) } }
        }
    }

    /// Updates the one activity, or starts it. Whether one exists is decided and the new one requested under the lock, so two updates arriving together cannot start two.
    func show(_ state: LaydioPlayAttributes.ContentState, startIfNeeded: Bool) {
        let content = ActivityContent(state: state, staleDate: nil)
        let target: Activity<LaydioPlayAttributes>? = lock.withLock {
            if current == nil, startIfNeeded { current = try? Activity.request(attributes: LaydioPlayAttributes(), content: content, pushType: nil) }
            return current
        }
        guard let target else { return }
        let h = Handle(a: target); let c = SendableContent(content: content)
        Task.detached { await h.a.update(c.content) }
    }

    func end() {
        let target: Activity<LaydioPlayAttributes>? = lock.withLock { let a = current; current = nil; return a }
        guard let target else { return }
        let h = Handle(a: target)
        Task.detached { await h.a.end(nil, dismissalPolicy: .immediate) }
    }

    private struct Handle: @unchecked Sendable { let a: Activity<LaydioPlayAttributes> }
    private struct SendableContent: @unchecked Sendable { let content: ActivityContent<LaydioPlayAttributes.ContentState> }
}
#endif
