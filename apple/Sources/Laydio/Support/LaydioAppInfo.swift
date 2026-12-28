import Foundation

/// The one place for the app's name, owner, contact addresses and web pages. Every screen that shows or opens one of them reads it here.
enum LaydioAppInfo {
    static let productName = "Laydio Music Beta"
    /// The studio name shown to people, as on the website. The licence file names the copyright holder.
    static let developer = "Reddy Apps"
    static let copyright = "© 2026 Reddy Apps"

    static let contactEmail = "contact@reddyapps.app"
    static let supportEmail = "contact@reddyapps.app"

    static let siteRoot = "https://reddyapps.app/apps/laydio"
    static var website: URL { URL(string: siteRoot)! }
    static var supportPage: URL { URL(string: siteRoot + "/support")! }
    static var privacyPage: URL { URL(string: siteRoot + "/privacy")! }
    static var guidePage: URL { URL(string: siteRoot + "/guide")! }
    static var releaseNotesPage: URL { URL(string: siteRoot + "/release-notes")! }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }

    /// "0.1.45 (312)", or whichever of the two is known.
    static var versionLine: String {
        switch (version.isEmpty, build.isEmpty) {
        case (false, false): return "\(version) (\(build))"
        case (false, true): return version
        case (true, false): return build
        default: return ""
        }
    }

    /// A message the person's own mail app opens, ready to review. Nothing is sent until they press Send there.
    static func mailDraft(to address: String, subject: String, body: String = "") -> URL? {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        var items = [URLQueryItem(name: "subject", value: subject)]
        if !body.isEmpty { items.append(URLQueryItem(name: "body", value: body)) }
        c.queryItems = items
        return c.url
    }

    /// What a bug report or a question about the app needs: versions and settings only. No library, no track or artist names, no logins, no addresses.
    static func systemReport(extra: [(String, String)] = [], now: Date = Date()) -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #if os(macOS)
        let platform = "macOS " + os
        #else
        let platform = "iOS " + os
        #endif
        var lines = [
            "\(productName) \(versionLine)",
            "System: \(platform)",
            "Language: \(Locale.preferredLanguages.first ?? "unknown")",
            "Region: \(Locale.current.region?.identifier ?? "unknown")",
            "Time zone: \(TimeZone.current.identifier)",
            "Report made: \(ISO8601DateFormatter().string(from: now))"
        ]
        for (k, v) in extra { lines.append("\(k): \(v)") }
        return lines.joined(separator: "\n")
    }
}
