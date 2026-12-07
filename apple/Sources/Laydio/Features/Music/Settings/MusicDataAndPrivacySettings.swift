import SwiftUI
import UniformTypeIdentifiers

/// The library backup as a file the person saves: the JSON written by `MusicLibrary.exportJSON`.
struct MusicBackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Export and import of the whole library as one file.
struct MusicBackupSettingsGroup: View {
    let hub: MusicHub
    @State private var exportFile: MusicBackupFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var note: String?

    var body: some View {
        MusicSettingsGroup(title: "Backup", footer: "Your library as one file you keep.") {
            MusicSettingsActions {
                Button("Export library…") { exportFile = MusicBackupFile(data: hub.library.exportJSON()); exporting = true }.accessibilityLabel(Text("Export your music library")).atlas("control.music.settingsDataAndPrivacyExportYourMusicLibrary")
                Button("Import library…") { importing = true }.accessibilityLabel(Text("Import a music library")).atlas("control.music.settingsDataAndPrivacyImportAMusicLibrary")
            }
            if let note { MusicNote(text: note) }
        }
        .fileExporter(isPresented: $exporting, document: exportFile, contentType: .json, defaultFilename: "Music library") { result in
            if case .failure(let e) = result { note = hub.loadError(e) } else { note = Localized.string("Library saved.") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in importBackup(r) }
    }

    private func importBackup(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let e): note = hub.loadError(e)
        case .success(let url):
            Task { @MainActor in
                do { _ = hub.library.importBackup(try await MusicLibraryImport.read(url)); note = Localized.string("Library imported.") }
                catch { note = Localized.string("That file is not a music library backup.") }
            }
        }
    }
}

/// Keeps the library the same on the person's other devices. Shared by every platform.
struct MusicCloudSyncGroup: View {
    let hub: MusicHub
    @State private var on = true
    @State private var handoff = true
    @State private var prompt = true

    private var statusText: String {
        guard on else { return Localized.string("Off. This device keeps its own library.") }
        switch hub.sync.status {
        case .off: return Localized.string("Starting…")
        case .unavailable: return Localized.string("iCloud Drive is not available. Sign in to iCloud on this device and allow Laydio in Settings.")
        case .syncing: return Localized.string("Syncing…")
        case .idle(let last):
            guard let last else { return Localized.string("Up to date.") }
            return Localized.string("Up to date. Last checked") + " " + last.formatted(.relative(presentation: .named))
        }
    }

    var body: some View {
        MusicSettingsGroup(title: "iCloud sync", footer: "Likes, playlists, follows, saved albums, history, blocked items and pins follow you to your other devices through your own iCloud Drive. Nothing goes to a server of ours. Downloads and sign-ins are not synced.") {
            MusicToggleRow(title: "Sync with iCloud", detail: statusText, isOn: Binding(get: { on }, set: { on = $0; hub.setSync($0) }))
            if on {
                MusicToggleRow(title: "Handoff", info: "Offer what is playing here to your other devices, and pause here when one of them takes over.",
                               isOn: Binding(get: { handoff }, set: { handoff = $0; hub.setHandoff($0) }))
                MusicToggleRow(title: "Offer to continue when I open the app", info: "If another device played more recently, ask whether to continue its song here. Nothing plays until you say yes.",
                               isOn: Binding(get: { prompt }, set: { prompt = $0; hub.setPickupPrompt($0) }))
            }
        }
        .onAppear { on = hub.isSyncOn; handoff = hub.isHandoffOn; prompt = hub.isPickupPromptOn }
    }
}

/// Saves the songs the person is likely to want for offline play, by themselves. Off until switched on. Shared by every platform.
struct MusicSmartOfflineGroup: View {
    let hub: MusicHub
    @State private var on = false
    @State private var wifiOnly = true
    @State private var limit = 2
    @State private var confirmRemove = false

    private var status: String {
        let o = hub.smartOffline
        guard on else { return Localized.string("Off. Nothing is saved automatically.") }
        let size = ByteCountFormatter.string(fromByteCount: o.savedBytes, countStyle: .file)
        return Localized.string("%1$@ songs saved, %2$@ of %3$@ GB.", String(o.savedCount), size, String(limit))
    }

    var body: some View {
        MusicSettingsGroup(title: "Smart offline", footer: "Saves the songs you like and play most so they play without a connection. It stays within the storage limit, removes only songs it saved itself, and pauses in Low Power Mode and when the device is nearly full. Your own downloads are never touched.") {
            MusicToggleRow(title: "Save songs for offline", detail: status, isOn: Binding(get: { on }, set: { on = $0; hub.smartOffline.setOn($0) }))
            if on {
                MusicToggleRow(title: "Only on Wi-Fi", detail: "Do not use mobile data or a hotspot for these downloads.", isOn: Binding(get: { wifiOnly }, set: { wifiOnly = $0; hub.smartOffline.setWifiOnly($0) }))
                MusicSettingsRow(title: "Storage limit", atlas: nil, detail: nil, info: nil) {
                    Picker("", selection: Binding(get: { limit }, set: { limit = $0; hub.smartOffline.setLimitGB($0) })) {
                        ForEach(MusicSmartOffline.limitChoices, id: \.self) { Text(verbatim: "\($0) GB").tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                MusicButtonRow(title: "Remove saved songs", button: "Remove…", role: .destructive) { confirmRemove = true }
            }
        }
        .confirmationDialog("Remove the songs Smart offline saved?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { hub.smartOffline.removeSaved() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your own downloads stay.") }
        .onAppear { on = hub.smartOffline.isOn; wifiOnly = hub.smartOffline.wifiOnly; limit = hub.smartOffline.limitGB }
    }
}

/// What stays on this device, when a source is contacted, and the wipe.
struct MusicDataPrivacyGroup: View {
    let hub: MusicHub
    @State private var confirmWipe = false

    var body: some View {
        MusicSettingsGroup(title: "Your data", footer: "Downloads stay on this device, and your library syncs only through your own iCloud Drive if you leave that on. There is no account and no analytics. A source contacts its service when you search, play or open a page.") {
            MusicButtonRow(title: "Delete all music data", button: "Delete…", role: .destructive) { confirmWipe = true }
        }
        .confirmationDialog("Delete all music data?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { Task { await hub.wipeAll() } }.atlas("control.music.settingsDataAndPrivacyDeleteEverything")
            Button("Cancel", role: .cancel) {}.atlas("control.music.settingsDataAndPrivacyCancel")
        } message: { Text("This removes your likes, playlists, followed artists, saved albums, history, downloads, stats and cached covers from this device. It cannot be undone.") }
    }
}

/// The last changes to which sources are on, so a source that is off when expected can be explained.
struct MusicSourceChangesGroup: View {
    let hub: MusicHub
    private let shown = 10

    var body: some View {
        let all = hub.registry.changeLog
        let rows = Array(all.suffix(shown).reversed())
        return MusicSettingsGroup(title: "Recent source changes", count: all.isEmpty ? nil : Localized.string("Last %d of %d", rows.count, all.count),
                                  footer: "Only a switch, the setup screen, a plugin or a wipe changes a source.") {
            if rows.isEmpty { MusicNote(text: "No changes yet.") }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, c in
                let name = hub.registry.provider(id: c.id).map { MusicSourceDisplay.name(for: $0.info) } ?? c.id
                MusicValueRow(title: name + " " + Localized.string(c.on ? "on" : "off"),
                                 value: Localized.string(Self.reasonLabel(c.reason)) + " · " + c.at.formatted(date: .abbreviated, time: .shortened))
            }
        }
    }

    private static func reasonLabel(_ r: MusicChangeReason) -> String {
        switch r { case .switch: "switch"; case .setup: "setup"; case .wipe: "wipe"; case .migration: "migration"; case .plugin: "add-on"; case .unregister: "removed"; case .newSource: "turned on because it is new" }
    }
}

struct MusicAboutGroup: View {
    var body: some View {
        MusicSettingsGroup(title: "About") {
            MusicValueRow(title: "Version", value: MusicSettingsPage.versionText)
            #if os(macOS)
            MusicButtonRow(title: "Updates", detail: LaydioUpdater.shared.isAvailable ? "Laydio checks about once a day." : "Only the downloaded app checks for updates.",
                           button: "Check for Updates…", disabled: !LaydioUpdater.shared.isAvailable) { LaydioUpdater.shared.checkForUpdates() }
            #endif
        }
    }
}
