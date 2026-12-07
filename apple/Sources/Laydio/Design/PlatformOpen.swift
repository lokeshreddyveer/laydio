import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Opens an outside address (a trailer, an article) in the system's own app, on every platform.
@MainActor
enum PlatformOpen {
    static func url(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}
