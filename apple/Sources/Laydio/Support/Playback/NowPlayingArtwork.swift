import Foundation
#if canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif
import MediaPlayer

// From Laydio `Playback/NowPlayingService.swift`: the artwork builder for the system's Now Playing card. The rest of that file serves the video player.
enum NowPlayingService {
    private struct ImageBox: @unchecked Sendable { let image: PlatformImage }

    /// macOS calls an artwork's image handler on its own background queue. The handler therefore must not be tied to the main
    /// actor: a closure written inside a main-actor class would be, and Swift stops the app when the system calls it from
    /// another thread. Built in a nonisolated function so it is an ordinary thread-safe closure.
    nonisolated static func makeArtwork(_ image: CGImage) -> MPMediaItemArtwork {
        #if canImport(AppKit)
        let box = ImageBox(image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
        #else
        let box = ImageBox(image: UIImage(cgImage: image))
        #endif
        return MPMediaItemArtwork(boundsSize: box.image.size) { _ in box.image }
    }
}
