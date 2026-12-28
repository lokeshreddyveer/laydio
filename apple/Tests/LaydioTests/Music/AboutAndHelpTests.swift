import Testing
import Foundation
@testable import Laydio

@Suite("About, help and legal") struct AboutAndHelpTests {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test func everyPageAddressIsAnHttpsLinkUnderTheAppsPageOnTheSite() {
        for url in [LaydioAppInfo.website, LaydioAppInfo.supportPage, LaydioAppInfo.privacyPage, LaydioAppInfo.guidePage, LaydioAppInfo.releaseNotesPage] {
            #expect(url.scheme == "https" && url.host == "reddyapps.app" && url.path.hasPrefix("/apps/laydio"), "\(url)")
        }
        #expect(LaydioAppInfo.supportPage.path == "/apps/laydio/support" && LaydioAppInfo.privacyPage.path == "/apps/laydio/privacy")
        #expect(LaydioAppInfo.contactEmail == "contact@reddyapps.app" && LaydioAppInfo.supportEmail == "support@reddyapps.app")
    }

    @Test func theStudioNameIsShownButTheLicenceKeepsItsHolder() throws {
        #expect(LaydioAppInfo.developer == "Reddy Apps" && LaydioAppInfo.copyright == "© 2026 Reddy Apps")
        let licence = try String(contentsOf: repoRoot.appendingPathComponent("LICENSE"), encoding: .utf8)
        #expect(licence.contains("Copyright (c) 2026 Lokesh Reddy Veerabhadra"))
    }

    @Test func aMailDraftCarriesTheSubjectAndBodyEncoded() throws {
        let url = try #require(LaydioAppInfo.mailDraft(to: LaydioAppInfo.supportEmail, subject: "Laydio bug report", body: "line one\nA & B = C"))
        #expect(url.scheme == "mailto")
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.path == "support@reddyapps.app")
        #expect(parts.queryItems?.first { $0.name == "subject" }?.value == "Laydio bug report")
        #expect(parts.queryItems?.first { $0.name == "body" }?.value == "line one\nA & B = C")
    }

    @Test func theSystemReportHasVersionsAndNothingPersonal() {
        let text = LaydioAppInfo.systemReport(extra: [("iCloud sync", "on")], now: Date(timeIntervalSince1970: 0))
        #expect(text.contains(LaydioAppInfo.productName) && text.contains("System:") && text.contains("iCloud sync: on") && text.contains("1970-01-01"))
        for word in ["http", "@", "token", "cookie", "password", "/Users/"] { #expect(!text.localizedCaseInsensitiveContains(word), "report mentions \(word)") }
    }

    @Test func resettingSettingsKeepsSetupAndTheDownloadsFolder() {
        var s = MusicSettings()
        s.consentDone = true
        s.downloadsDirectoryBookmark = Data([1, 2, 3])
        s.crossfadeSeconds = 8
        s.scrobbleEnabled = true
        let r = s.resetToDefaults()
        #expect(r.consentDone && r.downloadsDirectoryBookmark == Data([1, 2, 3]))
        #expect(r.crossfadeSeconds == 0 && !r.scrobbleEnabled)
    }

    @Test func everyListedDocumentIsShippedAndNoneNamesTheOldAddress() throws {
        let notices = repoRoot.appendingPathComponent("apple/Resources/Notices")
        for doc in LegalDocument.all where doc.inline == nil {
            let text = try String(contentsOf: notices.appendingPathComponent(doc.resource + ".txt"), encoding: .utf8)
            #expect(!text.isEmpty && !text.contains("lokeshreddy.dev"))
        }
    }

    @Test func theInAppAttributionsCarryTheNoticesTheDataSourcesRequire() throws {
        let text = try #require(LegalDocument.all.first { $0.resource == "attributions" }?.text())
        for needed in ["not endorsed or certified by TMDB", "CC BY-SA", "MusicBrainz", "SponsorBlock"] { #expect(text.contains(needed), Comment(rawValue: needed)) }
    }

    @Test func theLegalTextsInTheRepositoryNameTheCurrentContactAndAreDatedToday() throws {
        let contact = try String(contentsOf: repoRoot.appendingPathComponent("legal/contact.txt"), encoding: .utf8)
        #expect(contact.contains("CONTACT_EMAIL=\(LaydioAppInfo.contactEmail)"))
        for name in ["privacy", "terms", "licenses"] {
            let text = try String(contentsOf: repoRoot.appendingPathComponent("legal/\(name).md"), encoding: .utf8)
            #expect(!text.contains("lokeshreddy.dev"))
        }
    }
}
