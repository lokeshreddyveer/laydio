import Foundation

/// Which family of device the app is on, for wording that names it ("this Mac" or "this device").
enum MusicPlatform {
    #if os(macOS)
    static let isMobile = false
    #else
    static let isMobile = true
    #endif
}
