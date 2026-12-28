import SwiftUI

extension MusicSettings {
    /// The same settings with everything back to its default, except what is not a preference: that setup was done, and the downloads folder the person picked.
    func resetToDefaults() -> MusicSettings {
        var fresh = MusicSettings()
        fresh.consentDone = consentDone
        fresh.downloadsDirectoryBookmark = downloadsDirectoryBookmark
        return fresh
    }
}

/// About, help, legal and system information, in this order. Used by the Mac settings window and the iPhone and iPad About page.
struct MusicAboutGroup: View {
    var body: some View {
        VStack(alignment: .leading, spacing: MusicSpace.lg) {
            MusicAppInfoGroup()
            MusicHelpGroup()
            MusicLegalGroup()
            MusicSystemInfoGroup()
        }
    }
}

/// Name, version, owner and website. The iPhone and iPad page puts the icon above this; on the Mac it is part of the group.
struct MusicAppInfoGroup: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        MusicSettingsGroup(title: "About") {
            #if os(macOS)
            HStack(spacing: MusicSpace.md) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                Text(verbatim: LaydioAppInfo.productName).musicScaledText(.card).foregroundStyle(ColorTokens.textPrimary)
            }
            .accessibilityElement(children: .combine)
            #endif
            MusicValueRow(title: "Version", value: LaydioAppInfo.versionLine)
            MusicValueRow(title: "Developer", value: LaydioAppInfo.developer)
            MusicValueRow(title: "Copyright", value: LaydioAppInfo.copyright)
            MusicButtonRow(title: "Website", detail: LaydioAppInfo.siteRoot.replacingOccurrences(of: "https://", with: ""), button: "Open") { openURL(LaydioAppInfo.website) }
            MusicButtonRow(title: "What's new", detail: "Release notes for every version.", button: "Open") { openURL(LaydioAppInfo.releaseNotesPage) }
            #if os(macOS)
            MusicButtonRow(title: "Updates", detail: LaydioUpdater.shared.isAvailable ? "Laydio checks about once a day." : "Only the downloaded app checks for updates.",
                           button: "Check for Updates…", disabled: !LaydioUpdater.shared.isAvailable) { LaydioUpdater.shared.checkForUpdates() }
            #endif
        }
    }
}

/// Where to read, ask and report. The mail buttons only open a draft in the person's own mail app; nothing is sent until they send it there.
struct MusicHelpGroup: View {
    @Environment(\.openURL) private var openURL

    private func draft(_ address: String, _ subject: String, body: String = "") {
        if let url = LaydioAppInfo.mailDraft(to: address, subject: subject, body: body) { openURL(url) }
    }

    var body: some View {
        MusicSettingsGroup(title: "Help and support",
                           footer: "The buttons that write to us open a message in your mail app for you to read and send yourself. Nothing is sent from Laydio.") {
            MusicButtonRow(title: "User guide", detail: "Getting started, shortcuts, questions and answers, and fixes.", button: "Open") { openURL(LaydioAppInfo.guidePage) }
            MusicButtonRow(title: "Support page", button: "Open") { openURL(LaydioAppInfo.supportPage) }
            MusicButtonRow(title: "Report a bug", detail: "A draft with your version and system, which you can edit.", button: "Write…") {
                draft(LaydioAppInfo.supportEmail, "Laydio bug report", body: MusicSystemInfoGroup.draftBody(for: "What happened, and what you expected"))
            }
            MusicButtonRow(title: "Request a feature", button: "Write…") { draft(LaydioAppInfo.supportEmail, "Laydio feature request") }
            MusicButtonRow(title: "Send feedback", button: "Write…") { draft(LaydioAppInfo.contactEmail, "Laydio feedback") }
            MusicButtonRow(title: "Report a security problem", detail: "Please describe it without including logins or personal files.", button: "Write…") {
                draft(LaydioAppInfo.contactEmail, "Laydio security report", body: MusicSystemInfoGroup.draftBody(for: "What you found, and how to repeat it"))
            }
        }
    }
}

/// The licence, the notices of the software Laydio includes, and the privacy policy.
struct MusicLegalGroup: View {
    @Environment(\.openURL) private var openURL
    @State private var shown: LegalDocument?

    var body: some View {
        MusicSettingsGroup(title: "Legal and licences",
                           footer: "Laydio is not open source. The notices below name every component it includes, with its licence. The Chromaprint source can be requested as described in its notice.") {
            MusicButtonRow(title: "Privacy policy", button: "Open") { openURL(LaydioAppInfo.privacyPage) }
            ForEach(LegalDocument.all) { doc in
                MusicButtonRow(title: doc.title, button: "Read") { shown = doc }
            }
        }
        .sheet(item: $shown) { MusicLegalTextSheet(document: $0) }
    }
}

struct LegalDocument: Identifiable, Hashable {
    let title: String
    let resource: String
    /// Text kept in the app itself rather than in a notice file.
    var inline: String? = nil
    var id: String { resource }

    static let all = [
        LegalDocument(title: "Laydio licence", resource: "LICENSE"),
        LegalDocument(title: "Open-source licences and data sources", resource: "attributions", inline: LegalText.licenses),
        LegalDocument(title: "Third-party notices", resource: "THIRD_PARTY_NOTICES"),
        LegalDocument(title: "Chromaprint notice and source offer", resource: "Chromaprint-NOTICE"),
        LegalDocument(title: "Spleeter notice", resource: "Spleeter-NOTICE")
    ]

    /// The text kept inside the app, or nil when this build does not carry it.
    func text(in bundle: Bundle = .main) -> String? {
        if let inline { return inline }
        guard let url = bundle.url(forResource: resource, withExtension: "txt", subdirectory: "Notices") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

struct MusicLegalTextSheet: View {
    let document: LegalDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: Localized.string(document.title)).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding()
            Divider()
            ScrollView {
                Text(verbatim: document.text() ?? Localized.string("This document is not included in this build."))
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 440)
        #endif
    }
}

/// The information a support message needs, shown before anything leaves the app. Copying is the person's own action.
struct MusicSystemInfoGroup: View {
    @State private var copied = false

    static func report() -> String {
        let hub = MusicHub.shared
        return LaydioAppInfo.systemReport(extra: [("iCloud sync", hub.isSyncOn ? "on" : "off"), ("Sources on", String(hub.registry.metadata.count))])
    }

    static func draftBody(for prompt: String) -> String { "\(prompt):\n\n\n\n---\n" + report() }

    var body: some View {
        let text = Self.report()
        MusicSettingsGroup(title: "System information",
                           footer: "Only versions and a few settings: no library, no song or artist names, no logins and no web addresses. It goes nowhere unless you copy it or put it in a message yourself.") {
            Text(verbatim: text).musicScaledText(.caption).foregroundStyle(ColorTokens.textSecondary).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            MusicSettingsActions {
                Button(copied ? "Copied" : "Copy system information") { Self.copy(text); copied = true }
                    .accessibilityLabel(Text("Copy system information"))
            }
        }
    }

    private static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

/// Puts every preference back to its default. Library, downloads and logins stay.
struct MusicResetPreferencesRow: View {
    let hub: MusicHub
    @State private var confirm = false

    var body: some View {
        MusicButtonRow(title: "Reset settings", detail: "Back to the defaults. Library, downloads and logins stay.", button: "Reset…", role: .destructive) { confirm = true }
            .confirmationDialog("Reset all settings?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Reset settings", role: .destructive) { hub.library.settings = hub.library.settings.resetToDefaults() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Settings go back to how they were when you first opened Laydio.") }
    }
}
