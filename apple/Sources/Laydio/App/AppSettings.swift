import SwiftUI
import Observation

/// Laydio's app-level preferences (Music keeps its own in `MusicSettings`): the theme, motion and the layout density.
@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()
    private let defaults: UserDefaults

    var theme: LaydioTheme { didSet { defaults.set(theme.rawValue, forKey: "laydio.theme"); ThemeStore.apply(theme) } }
    var typeface: LaydioTypeface { didSet { defaults.set(typeface.rawValue, forKey: LaydioTypeface.defaultsKey); TypefaceStore.apply(typeface) } }
    var reduceMotion: Bool { didSet { defaults.set(reduceMotion, forKey: "laydio.reduceMotion") } }
    var density: LayoutDensity { didSet { defaults.set(density.rawValue, forKey: "laydio.density") } }

    /// Every preference a Laydio settings backup carries: the app's own and Music's portable ones.
    nonisolated static let knownKeys: Set<String> = Set(["laydio.theme", LaydioTypeface.defaultsKey, "laydio.reduceMotion", "laydio.density"]).union(MusicDefaultsKeys.portable)

    init(defaults: UserDefaults = .app) {
        self.defaults = defaults
        // An earlier accent choice ("laydio.accent": Ember and the rest) is not carried over: the themes replace it, and Obsidian is the default.
        #if DEBUG
        let stored = LaydioTheme(stored: ProcessInfo.processInfo.environment["LAYDIO_THEME"] ?? defaults.string(forKey: "laydio.theme"))
        #else
        let stored = LaydioTheme(stored: defaults.string(forKey: "laydio.theme"))
        #endif
        ThemeStore.apply(stored)
        theme = stored
        #if DEBUG
        let face = LaydioTypeface(stored: ProcessInfo.processInfo.environment["LAYDIO_TYPEFACE"] ?? defaults.string(forKey: LaydioTypeface.defaultsKey))
        #else
        let face = LaydioTypeface(stored: defaults.string(forKey: LaydioTypeface.defaultsKey))
        #endif
        TypefaceStore.apply(face)
        typeface = face
        reduceMotion = defaults.bool(forKey: "laydio.reduceMotion")
        density = defaults.string(forKey: "laydio.density").flatMap(LayoutDensity.init(rawValue:)) ?? .compact
    }
}
