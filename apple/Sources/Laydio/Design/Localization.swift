import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif

#if canImport(SwiftUI)
extension String {
    /// A fixed piece of the app's own wording, looked up in the chosen language (Hindi and Telugu are provided; anything else stays as written).
    /// Used for text that is passed around as a String. Never use it for titles and names that come from a playlist.
    var loc: LocalizedStringKey { LocalizedStringKey(self) }
}
#endif

/// The language the app's own text is shown in. "system" follows the device; the others are the languages the app has text for.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, hi, te
    var id: String { rawValue }
    var label: String { switch self { case .system: "System"; case .en: "English"; case .hi: "हिन्दी"; case .te: "తెలుగు" } }
    /// nil leaves the environment alone, so the device language is used.
    var locale: Locale? { self == .system ? nil : Locale(identifier: rawValue) }
}

/// The app's own wording as a plain String, for text that is built in code (a duration, "34m left") and shown with `Text(verbatim:)` or a String.
/// It reads the same tables as `Text("literal")` does, in the language chosen in Settings (or the device's). Keys are the English text with
/// `%@` / `%d` placeholders. Without a table for the language it returns the English text, so tests and the Mac command line stay in English.
enum Localized {
    nonisolated static let language = Locked<AppLanguage>(.system)

    nonisolated static func string(_ key: String, _ args: CVarArg...) -> String {
        let format = resolved(key)
        return args.isEmpty ? format : String(format: format, locale: nil, arguments: args)
    }

    /// The wording for a key in the language in use, looked up once per language. A list row asks for the same few labels every time it is built,
    /// and each lookup read the device's languages, opened the table and scanned the text again; the answer for one key and one language never
    /// changes. The kept answers belong to the language they were looked up in, and the device's languages are read again when they change.
    private struct Lookups: Sendable {
        var code = ""
        var formats: [String: String] = [:]
    }
    private nonisolated static let lookups = Locked(Lookups())
    /// The app's own wording is a fixed set of keys; the bound only guards against a caller that passes text of its own as the key.
    nonisolated static let lookupCapacity = 8_192

    private nonisolated static func resolved(_ key: String) -> String {
        let code = activeCode
        if let hit = lookups.withLock({ $0.code == code ? $0.formats[key] : nil }) { return hit }
        var format = table(code: code)?.localizedString(forKey: key, value: key, table: nil) ?? key
        #if os(iOS)
        // The wording was written on the Mac; on iPhone and iPad it speaks of this device, in every language the app has a table for.
        format = onDevice(format)
        #endif
        let kept = format
        lookups.withLock { l in
            if l.code != code || l.formats.count >= lookupCapacity { l = Lookups(code: code) }
            l.formats[key] = kept
        }
        return format
    }

    /// The device's first language as a two-letter code, read once and again only when the system says the languages changed.
    private nonisolated static let systemCode = Locked<String?>(nil)
    /// Kept only so the observation lives as long as the app; Swift initialises a static once, on first use, safely across threads.
    private nonisolated(unsafe) static let localeWatch: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) { _ in systemCode.value = nil }
    private nonisolated static func deviceCode() -> String {
        _ = localeWatch
        if let c = systemCode.value { return c }
        let c = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        systemCode.value = c
        return c
    }

    /// "this Mac" in the English text and in the Hindi and Telugu tables, as the same words for "this device" (the tables translate the Mac sentence once).
    nonisolated static let deviceWording: [(mac: String, device: String)] = [
        ("this Mac", "this device"),
        ("इसी Mac", "इसी डिवाइस"), ("इस Mac", "इस डिवाइस"), ("आपके Mac", "आपके डिवाइस"),
        ("ఈ Mac", "ఈ పరికరం")
    ]
    nonisolated static func onDevice(_ text: String) -> String {
        guard text.contains("Mac") else { return text }
        return deviceWording.reduce(text) { $0.replacingOccurrences(of: $1.mac, with: $1.device) }
    }

    /// The plural form for a count in the language in use: English and Telugu use "one" only for 1; Hindi uses it for 0 and 1 (CLDR). Add a language here when it gets a table.
    nonisolated static func isOne(_ n: Int, code: String) -> Bool { code == "hi" ? (n == 0 || n == 1) : n == 1 }

    /// "1 title" / "5 titles" in the language in use. `one` and `other` are two full English keys with a single `%@` for the number
    /// ("%@ title", "%@ titles"); each has its own line in the Hindi and Telugu tables, so a language with other plural rules can word both.
    nonisolated static func plural(_ n: Int, one: String, other: String) -> String {
        string(isOne(n, code: activeCode) ? one : other, n.formatted())
    }

    /// The language code in use ("en", "hi", "te"), for keys of saved copies of text that was translated when it was fetched.
    nonisolated static var activeCode: String {
        let code = language.value.rawValue
        return code == "system" ? deviceCode() : code
    }

    private nonisolated static func table(code: String) -> Bundle? {
        guard code == "hi" || code == "te", let path = Bundle.main.path(forResource: code, ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }
}
