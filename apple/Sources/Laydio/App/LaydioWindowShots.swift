#if DEBUG && os(macOS)
import AppKit
import SwiftUI

/// Debug builds only: renders Laydio's own window to PNG files so the real app can be checked by eye without screen-recording permission.
///     LAYDIO_WINDOW_SHOTS=/some/folder  LAYDIO_WINDOW_SHOT_SECTIONS=home,explore,library  open Laydio.app
/// Each named Music section is opened in turn, given a few seconds to load, and drawn into <folder>/<section>.png. Nothing else changes.
@MainActor
enum LaydioWindowShots {
    static var folder: URL? { ProcessInfo.processInfo.environment["LAYDIO_WINDOW_SHOTS"].map { URL(fileURLWithPath: $0, isDirectory: true) } }
    static var isOn: Bool { folder != nil }

    static func run() async {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = (ProcessInfo.processInfo.environment["LAYDIO_WINDOW_SHOT_SECTIONS"] ?? "home").split(separator: ",").map(String.init)
        let wait = Double(ProcessInfo.processInfo.environment["LAYDIO_WINDOW_SHOT_WAIT"] ?? "") ?? 6
        try? await Task.sleep(for: .seconds(wait))
        for name in names {
            if let s = MusicSection.allCases.first(where: { $0.rawValue == name || $0.linkName == name }) { MusicHub.shared.nav.select(s) }
            try? await Task.sleep(for: .seconds(wait))
            capture(to: folder.appendingPathComponent(name + ".png"))
        }
        try? Data("done\n".utf8).write(to: folder.appendingPathComponent("done.txt"))
    }

    static func capture(to url: URL) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.frame.width > 400 }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
