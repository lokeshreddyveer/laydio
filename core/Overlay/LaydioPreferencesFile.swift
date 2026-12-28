import Foundation

/// Preferences that survive a restart. Outside Apple's systems Foundation's own preference store was never found to reach the disk here
/// (on Android no file was written at all), so the engine keeps its own copy: read into `UserDefaults.app` at start, written after a request
/// that changed something.
@MainActor
enum LaydioPreferencesFile {
    private static var file: URL?
    private static var written: Data?
    /// The keys this app owns; the store also lists the system's.
    private static var keys: Set<String> = []

    static func load(from directory: URL) {
        let url = directory.appendingPathComponent("preferences.plist")
        file = url
        guard let data = try? Data(contentsOf: url),
              let saved = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { return }
        for (key, value) in saved { UserDefaults.app.set(value, forKey: key) }
        keys = Set(saved.keys)
        written = data
    }

    /// Requests that only read. Anything not listed here may change a preference, so it is saved after (a new method fails safe).
    static let readOnlyMethods: Set<String> = ["library", "home", "find", "lyrics", "more", "settings.get", "taste.get", "radio.list", "podcast.top", "podcast.search",
                                               "podcast.show", "explore.chart", "explore.collections", "explore.collection", "server.cover"]

    static func save(after method: String) { if !readOnlyMethods.contains(method) { save() } }

    static func save() {
        guard let file else { return }
        let all = UserDefaults.app.dictionaryRepresentation()
        var kept: [String: Any] = [:]
        for (key, value) in all where keys.contains(key) || isOurs(key) {
            if PropertyListSerialization.propertyList(value, isValidFor: .binary) { kept[key] = value }
        }
        keys.formUnion(kept.keys)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: kept, format: .binary, options: 0), data != written else { return }
        if (try? data.write(to: file, options: .atomic)) != nil { written = data }
    }

    /// Every preference the shared code writes is named with a dotted, lower-case prefix ("music.setup.done", "podcasts.library.v1").
    private static func isOurs(_ key: String) -> Bool {
        guard let first = key.first, first.isLowercase else { return false }
        return key.contains(".") && !key.hasPrefix("com.apple")
    }
}
