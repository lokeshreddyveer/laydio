#if os(iOS) && canImport(CarPlay)
import Foundation
import UIKit
import CarPlay

/// Laydio in the car. A CarPlay audio app shows only what Apple's templates allow: a tab bar with the library, recently played and Now Playing, in big list rows. The audio itself
/// is the same player the phone uses. CarPlay needs Apple's CarPlay (audio) entitlement, which Apple grants per app; until it is granted this scene is never created.
@MainActor
final class LaydioCarPlaySceneDelegate: UIResponder, @preconcurrency CPTemplateApplicationSceneDelegate {
    private var controller: CPInterfaceController?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        controller = interfaceController
        let hub = MusicHub.shared
        hub.attach()
        let tabs = CPTabBarTemplate(templates: [libraryTab(hub), recentTab(hub), CPNowPlayingTemplate.shared])
        interfaceController.setRootTemplate(tabs, animated: false, completion: nil)
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        controller = nil
    }

    // MARK: tabs

    private func libraryTab(_ hub: MusicHub) -> CPListTemplate {
        var rows: [CPListItem] = []
        if !hub.library.liked.isEmpty {
            rows.append(row(Localized.string("Shuffle liked songs"), detail: nil, symbol: "shuffle") { hub.playShuffled(hub.library.liked, sourceName: Localized.string("Liked songs")); self.showNowPlaying() })
            rows.append(row(Localized.string("Liked songs"), detail: String(hub.library.liked.count), symbol: "heart.fill") { self.push(self.trackList(Localized.string("Liked songs"), hub.library.liked, hub: hub)) })
        }
        for pl in hub.library.playlists.filter({ !$0.tracks.isEmpty }).prefix(max(0, CPListTemplate.maximumItemCount - rows.count)) {
            rows.append(row(pl.name, detail: String(pl.tracks.count), symbol: "music.note.list") { self.push(self.trackList(pl.name, pl.tracks, hub: hub)) })
        }
        let t = CPListTemplate(title: Localized.string("Library"), sections: [CPListSection(items: rows)])
        t.tabImage = UIImage(systemName: "music.note.house") ?? UIImage()
        return t
    }

    private func recentTab(_ hub: MusicHub) -> CPListTemplate {
        let recent = Array(MusicHomeHeader.recentTracks(hub: hub, now: Date()).prefix(CPListTemplate.maximumItemCount))
        let rows = recent.enumerated().map { i, t in
            row(t.title, detail: t.artistLine, symbol: nil) { hub.play(Array(recent), at: i, sourceName: Localized.string("Recently played")); self.showNowPlaying() }
        }
        let t = CPListTemplate(title: Localized.string("Recently played"), sections: [CPListSection(items: rows)])
        t.tabImage = UIImage(systemName: "clock") ?? UIImage()
        return t
    }

    private func trackList(_ title: String, _ tracks: [MusicTrack], hub: MusicHub) -> CPListTemplate {
        let shown = Array(tracks.prefix(CPListTemplate.maximumItemCount))
        let rows = shown.enumerated().map { i, t in
            row(t.title, detail: t.artistLine, symbol: nil) { hub.play(shown, at: i, sourceName: title); self.showNowPlaying() }
        }
        return CPListTemplate(title: title, sections: [CPListSection(items: rows)])
    }

    // MARK: pieces

    private func row(_ text: String, detail: String?, symbol: String?, action: @escaping @MainActor () -> Void) -> CPListItem {
        let item = CPListItem(text: text, detailText: detail, image: symbol.flatMap { UIImage(systemName: $0) })
        item.handler = { _, completion in
            Task { @MainActor in action(); completion() }
        }
        return item
    }

    private func push(_ t: CPTemplate) { controller?.pushTemplate(t, animated: true, completion: nil) }

    private func showNowPlaying() {
        guard let controller, controller.topTemplate !== CPNowPlayingTemplate.shared else { return }
        controller.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }
}
#endif
