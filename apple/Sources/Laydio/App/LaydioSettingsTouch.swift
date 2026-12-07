import SwiftUI

// Settings on iPhone and iPad. The same settings, stores and sections as the Mac (every row is bound to the setting it changes, so what it shows is the
// engine's own state); only the composition is touch-made: five groups on a black page, one row per place, a page per place, and on a wide iPad the
// list beside the open page. Nothing here checks a source or measures storage when Settings opens; each page measures its own figures when it is shown.

/// One place in Settings. Pure, so the order, the groups and the mapping from the Mac's tabs are tested without a screen.
enum LaydioSettingsPane: String, CaseIterable, Identifiable, Hashable, Sendable {
    case playback, sound, lyrics, recommendations
    case appearance, languages
    case sources, accounts, podcasts, radio, localMusic
    case downloads, storage, backup, history
    case devices, notifications, accessibility, diagnostics, about
    var id: String { rawValue }

    enum Group: String, CaseIterable, Sendable {
        case listening, personalization, content, storage, application
        var title: String {
            switch self {
            case .listening: Localized.string("Listening")
            case .personalization: Localized.string("Personalization")
            case .content: Localized.string("Content and Sources")
            case .storage: Localized.string("Storage and Data")
            case .application: Localized.string("Application")
            }
        }
        var panes: [LaydioSettingsPane] { LaydioSettingsPane.allCases.filter { $0.group == self } }
    }

    var group: Group {
        switch self {
        case .playback, .sound, .lyrics, .recommendations: .listening
        case .appearance, .languages: .personalization
        case .sources, .accounts, .podcasts, .radio, .localMusic: .content
        case .downloads, .storage, .backup, .history: .storage
        case .devices, .notifications, .accessibility, .diagnostics, .about: .application
        }
    }

    var title: String {
        switch self {
        case .playback: Localized.string("Playback")
        case .sound: Localized.string("Audio Quality and Effects")
        case .lyrics: Localized.string("Lyrics")
        case .recommendations: Localized.string("Autoplay and Recommendations")
        case .appearance: Localized.string("Appearance")
        case .languages: Localized.string("Languages and Region")
        case .sources: Localized.string("Music Sources")
        case .accounts: Localized.string("Accounts and Scrobbling")
        case .podcasts: Localized.string("Podcasts")
        case .radio: Localized.string("Radio")
        case .localMusic: Localized.string("Local Music and Library")
        case .downloads: Localized.string("Downloads")
        case .storage: Localized.string("Cache and Storage")
        case .backup: Localized.string("Backup and Restore")
        case .history: Localized.string("History and Privacy")
        case .devices: Localized.string("Devices and Rooms")
        case .notifications: Localized.string("Notifications")
        case .accessibility: Localized.string("Accessibility")
        case .diagnostics: Localized.string("Diagnostics")
        case .about: Localized.string("About Laydio")
        }
    }

    /// One monochrome symbol per place.
    var symbol: String {
        switch self {
        case .playback: "play.circle"
        case .sound: "slider.vertical.3"
        case .lyrics: "quote.bubble"
        case .recommendations: "sparkles"
        case .appearance: "paintbrush"
        case .languages: "character.bubble"
        case .sources: "square.stack.3d.up"
        case .accounts: "person.crop.circle"
        case .podcasts: "mic"
        case .radio: "dot.radiowaves.left.and.right"
        case .localMusic: "folder"
        case .downloads: "arrow.down.circle"
        case .storage: "internaldrive"
        case .backup: "externaldrive.badge.timemachine"
        case .history: "hand.raised"
        case .devices: "airplayaudio"
        case .notifications: "bell.badge"
        case .accessibility: "accessibility"
        case .diagnostics: "stethoscope"
        case .about: "info.circle"
        }
    }

    /// Where a request to open the Mac's settings tab (and block) lands on iPhone and iPad.
    static func from(_ route: MusicSettingsRoute) -> LaydioSettingsPane? {
        let a = route.anchor ?? ""
        switch route.tab {
        case .general: return a == "general.accessibility" ? .accessibility : (a.isEmpty ? nil : .appearance)
        case .playback:
            switch a {
            case "playback.quality", "playback.automix", "playback.karaoke", "playback.output": return .sound
            case "playback.display", "playback.motion": return .appearance
            case "playback.catalog": return .sources
            default: return a.isEmpty ? nil : .playback
            }
        case .lyrics: return .lyrics
        case .plugins: return a == "plugins.accounts" || a == "plugins.scrobbling" ? .accounts : .sources
        case .data: return a == "data.local" ? .localMusic : (a == "data.backup" ? .backup : .storage)
        case .devices: return .devices
        case .privacy:
            switch a {
            case "privacy.about": return .about
            case "privacy.problems": return .diagnostics
            case "privacy.taste": return .recommendations
            default: return .history
            }
        }
    }

    /// The panes a settings search entry opens, by the Mac tab and block it names.
    static func from(entry e: MusicSettingsEntry) -> LaydioSettingsPane {
        from(MusicSettingsRoute(tab: e.tab, anchor: e.anchor)) ?? .playback
    }
}

#if os(iOS)
import UIKit

/// Settings as a sheet or a page: the grouped list, and the chosen place. A wide iPad shows both side by side; a phone pushes the place.
struct LaydioSettingsScreen: View {
    let hub: MusicHub
    var route = MusicSettingsRoute()
    var onClose: (() -> Void)?
    @State private var path: [LaydioSettingsPane] = []
    @State private var selection: LaydioSettingsPane?
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        Group {
            if width == .regular {
                NavigationSplitView {
                    LaydioSettingsRoot(hub: hub, onClose: onClose, choose: { selection = $0 }, chosen: selection)
                        .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 380)
                } detail: {
                    NavigationStack {
                        LaydioSettingsPaneView(hub: hub, pane: selection ?? .playback, close: close, go: go)
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack(path: $path) {
                    LaydioSettingsRoot(hub: hub, onClose: onClose, choose: { path = [$0] }, chosen: nil)
                        .navigationDestination(for: LaydioSettingsPane.self) { LaydioSettingsPaneView(hub: hub, pane: $0, close: close, go: go) }
                }
            }
        }
        .preferredColorScheme(.dark)
        // Settings follows the theme (the person's accent, or the Material palette they chose) and never the playing cover, so switches, sliders and menus keep one steady colour.
        // Modifiers apply inside-out: tint reads the accent that the Material theme sets, and that reads the base set last.
        .modifier(LaydioTintFromAccent())
        .musicMaterialTheme(for: [])
        .environment(\.laydioAccent, ColorTokens.accent)
        .environment(\.musicTint, nil)
        .onAppear { open(route) }
        .onChange(of: route) { _, r in open(r) }
    }

    private func open(_ r: MusicSettingsRoute) {
        guard let p = LaydioSettingsPane.from(r) else { if width == .regular, selection == nil { selection = .playback }; return }
        if width == .regular { selection = p } else { path = [p] }
    }

    /// From one place to another inside Settings (Sources → Lyrics order): pushed on a phone, so Back returns to where it was; chosen in the iPad sidebar.
    private func go(_ r: MusicSettingsRoute) {
        guard let p = LaydioSettingsPane.from(r) else { return }
        if width == .regular { selection = p } else if path.last != p { path.append(p) }
    }

    /// Leaves Settings for another place in Laydio (Downloads, Devices, the setup): the sheet closes first, so the place opens on the page beneath.
    private func close() { onClose?() }
}

/// The list of places: a large title, a search over every setting, and the five groups. Each row says where it leads and, for the common ones, its current value.
struct LaydioSettingsRoot: View {
    let hub: MusicHub
    var onClose: (() -> Void)?
    let choose: (LaydioSettingsPane) -> Void
    var chosen: LaydioSettingsPane?
    @State private var query = ""

    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(LaydioSettingsPane.Group.allCases, id: \.self) { g in
                    Section {
                        ForEach(g.panes) { p in row(p) }
                    } header: { Text(g.title) }
                }
                Section {} footer: {
                    Text(verbatim: "Laydio " + MusicSettingsPage.versionText).font(.footnote).foregroundStyle(ColorTokens.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center).padding(.top, 8)
                }
            } else {
                results
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black)
        .navigationTitle(Localized.string("Settings"))
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, prompt: Text(Localized.string("Search Settings")))
        .autocorrectionDisabled()
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Localized.string("Done"), action: onClose).fontWeight(.semibold).keyboardShortcut(.cancelAction)
                }
            }
        }
    }

    private func row(_ p: LaydioSettingsPane) -> some View {
        Button { choose(p) } label: {
            HStack(spacing: 14) {
                Image(systemName: p.symbol).font(.laydio(15, weight: .medium)).foregroundStyle(ColorTokens.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.1)))
                    .accessibilityHidden(true)
                // Values are short words ("High", "On", "2 languages") shown whole; a long name wraps between words instead.
                Text(p.title).foregroundStyle(ColorTokens.textPrimary)
                Spacer(minLength: 8)
                if let v = value(p) { Text(v).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).lineLimit(1).fixedSize() }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(ColorTokens.textTertiary).accessibilityHidden(true)
            }
            .frame(minHeight: MusicTokens.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(chosen == p ? Color.white.opacity(0.14) : Color.white.opacity(0.06))
        .accessibilityAddTraits(chosen == p ? .isSelected : [])
        .accessibilityValue(value(p) ?? "")
    }

    /// The current value of the common places, read from their settings (nothing is measured or fetched here).
    private func value(_ p: LaydioSettingsPane) -> String? {
        let s = hub.library.settings
        switch p {
        case .sound: return Localized.string(MusicQualityText.title(s.audioQuality))
        case .recommendations: return s.endlessPlayback ? Localized.string("On") : Localized.string("Off")
        case .languages:
            let n = MusicTastePreferences.shared.prefs.languages.count
            return n == 0 ? nil : Localized.plural(n, one: "%@ language", other: "%@ languages")
        case .history: return MusicPrivateListening.shared.isOn ? Localized.string("Private") : nil
        default: return nil
        }
    }

    /// Every setting whose words match, grouped by the place it lives in.
    @ViewBuilder private var results: some View {
        let groups = MusicSettingsSearch.search(query, in: MusicSettingsSearch.index)
        if groups.isEmpty {
            Section { Text(Localized.string("Nothing matches “%@”.", query)).foregroundStyle(ColorTokens.textSecondary) }
                .listRowBackground(Color.white.opacity(0.06))
        }
        ForEach(groups, id: \.tab) { g in
            Section {
                ForEach(g.entries) { e in
                    let p = LaydioSettingsPane.from(entry: e)
                    Button { choose(p) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Localized.string(e.title)).foregroundStyle(ColorTokens.textPrimary)
                            Text(p.title).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: MusicTokens.hitTarget, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.white.opacity(0.06))
                }
            } header: { Text(Localized.string(g.tab.title)) }
        }
    }
}

// MARK: pages

/// One place's page: its groups on the black page, as wide as reads well (never stretched across an iPad), with the place's name as an inline title.
struct LaydioSettingsPaneView: View {
    let hub: MusicHub
    let pane: LaydioSettingsPane
    let close: () -> Void
    var go: (MusicSettingsRoute) -> Void = { _ in }
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) { content }
                .toggleStyle(SettingsSwitchStyle())
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 40)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(pane.title)
        .navigationBarTitleDisplayMode(.inline)
        .id(pane)
    }

    private func binding<V>(_ kp: WritableKeyPath<MusicSettings, V>) -> Binding<V> {
        Binding(get: { hub.library.settings[keyPath: kp] }, set: { hub.library.settings[keyPath: kp] = $0 })
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .playback:
            MusicPlayerSettingsSection(hub: hub)
        case .sound:
            MusicSettingsGroup(title: "Audio", footer: "One quality for streaming and downloads; a source that cannot reach it plays its best. Changing it applies from the next song, so what is playing is not restarted.") {
                MusicPickerRow(title: "Audio quality", selection: binding(\.audioQuality), options: MusicQualityText.all.map { ($0, MusicQualityText.title($0)) })
                MusicToggleRow(title: "Skip non-music parts", info: "Skips intros, sponsor reads and silence in YouTube tracks. A community service is asked which parts to skip, using only a short hash of the video id.",
                               isOn: binding(\.skipNonMusicSegments))
                MusicToggleRow(title: "Write song details into downloads", info: "Saves the title, artist, album and cover art inside each download.", isOn: binding(\.tagDownloads))
            }
            MusicAutomixSettingsSection(hub: hub)
            MusicKaraokeSettingsSection(hub: hub)
            MusicOutputDeviceSettingsSection(hub: hub)
        case .lyrics:
            MusicLyricsSettingsSection(hub: hub)
        case .recommendations:
            MusicTasteGroup(hub: hub)
            MusicSettingsGroup(title: "Hidden and blocked", footer: "Hidden songs and artists still play when you pick them yourself.") {
                MusicButtonRow(title: "Never Play List", button: "Open") { close(); hub.open(.blacklist) }
                MusicButtonRow(title: "Hidden Recommendations", detail: hiddenDetail, button: "Clear", disabled: MusicHiddenRecommendations.shared.set.isEmpty) {
                    MusicHiddenRecommendations.shared.clear()
                }
            }
        case .appearance:
            MusicThemeSettingsSection(hub: hub)
            MusicSettingsGroup(title: "Player look") {
                MusicToggleRow(title: "Wavy seek bar", info: "Draws the seek bar as a gentle wave that moves while a song plays. Off draws a plain line.",
                               isOn: Binding(get: { hub.library.settings.player.wavySeekBar }, set: { hub.library.settings.player.wavySeekBar = $0 }))
                MusicToggleRow(title: "Show music videos", info: "When a song has a music video, the full-screen player shows the picture with the sound. Songs without a video look the same.",
                               isOn: Binding(get: { hub.library.settings.player.videoMode }, set: { hub.library.settings.player.videoMode = $0 }))
            }
            MusicMotionSettingsSection(hub: hub)
        case .languages:
            LaydioLanguageSettings(hub: hub)
        case .sources:
            MusicRolesSettingsSection(hub: hub, open: { go(MusicSettingsRoute(tab: $0, anchor: $1)) })
            MusicInstalledSettingsSection(hub: hub, onRunSetup: { hub.library.settings.consentDone = false; close() })
            MusicSourcesSettingsSection(hub: hub)
            MusicOwnInstanceSettingsSection(hub: hub)
            MusicSubsonicSettingsSection(hub: hub)
            MusicMetadataSettingsSection(hub: hub)
            MusicCatalogSettingsSection(hub: hub)
            MusicExtrasSettingsSection(hub: hub, part: .updates)
        case .accounts:
            MusicAccountSettingsSection(hub: hub)
            MusicScrobbleSettingsSection(hub: hub)
        case .podcasts:
            LaydioPodcastSettings()
        case .radio:
            LaydioRadioSettings()
        case .localMusic:
            MusicExtrasSettingsSection(hub: hub)
        case .downloads:
            LaydioDownloadSettings(hub: hub, close: close)
        case .storage:
            MusicPlaybackSettingsSection(hub: hub)
            MusicSettingsGroup(title: "Artwork", footer: "Clearing a cache never removes downloads, imported files, playlists or your library. Covers and songs are fetched again when needed.") {
                MusicArtworkCacheRow()
            }
        case .backup:
            MusicCloudSyncGroup(hub: hub)
            MusicSmartOfflineGroup(hub: hub)
            MusicBackupSettingsGroup(hub: hub)
        case .history:
            MusicDataPrivacyGroup(hub: hub)
            MusicSourceChangesGroup(hub: hub)
        case .devices:
            MusicSettingsGroup(title: "Devices and rooms", footer: "Control Laydio from another device, or listen together with friends. Both are off until you start them.") {
                MusicButtonRow(title: "Devices", button: "Open") { close(); hub.nav.select(.devices) }
                MusicButtonRow(title: "Listen together", button: "Open") { close(); hub.nav.select(.room) }
            }
        case .notifications:
            MusicNoticeSettingsGroup(hub: hub)
        case .accessibility:
            MusicAccessibilitySettingsGroup()
        case .diagnostics:
            MusicPlaybackProblemsSection()
            MusicPerformanceSection()
        case .about:
            LaydioAboutHeader()
            MusicAboutGroup()
        }
    }

    private var hiddenDetail: String {
        let h = MusicHiddenRecommendations.shared.set
        return h.isEmpty ? Localized.string("Nothing hidden") : [h.tracks.isEmpty ? nil : Localized.plural(h.tracks.count, one: "%@ song hidden", other: "%@ songs hidden"), h.artists.isEmpty ? nil : Localized.plural(h.artists.count, one: "%@ artist hidden", other: "%@ artists hidden")].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: languages

/// Every kind of language kept apart: the music languages the person chose, the ones their listening shows (inferred, never written over a choice), podcast
/// languages, radio languages, the catalogue country, the interface language (the system's per-app setting) and lyrics translation.
struct LaydioLanguageSettings: View {
    let hub: MusicHub
    @State private var picking: Picking?
    @State private var podcastLanguages = PodcastLanguages.chosen()
    @State private var inferred: [MusicLanguage] = []
    private var store: MusicTastePreferences { .shared }
    private var radio: LiveRadioHub { .shared }

    enum Picking: String, Identifiable { case music, podcasts, radio; var id: String { rawValue } }

    var body: some View {
        let chosen = store.prefs.languages.compactMap { MusicLanguage(rawValue: $0) }.sorted { $0.englishName < $1.englishName }
        MusicSettingsGroup(title: "Music languages", footer: "Your choices come first in Home, Radio and autoplay. The language of what you are playing now still leads autoplay.") {
            MusicSettingsRow(title: "Languages you chose", detail: chosen.isEmpty ? Localized.string("None chosen") : chosen.map(\.displayName).joined(separator: ", ")) {
                Button(Localized.string("Edit")) { picking = .music }.musicButton(.secondary)
            }
            if !inferred.isEmpty {
                MusicValueRow(title: "Found in your listening", value: inferred.filter { !chosen.contains($0) }.prefix(4).map(\.displayName).joined(separator: ", "))
            }
        }
        MusicSettingsGroup(title: "Podcasts and radio", footer: "Podcast and radio languages are separate from music: Telugu music with English podcasts works as you would expect.") {
            MusicSettingsRow(title: "Podcast languages", detail: podcastLanguages.map { PodcastLanguages.name($0) }.joined(separator: ", ")) {
                Button(Localized.string("Edit")) { picking = .podcasts }.musicButton(.secondary)
            }
            MusicSettingsRow(title: "Radio languages", detail: radio.library.chosenLanguages.map { $0.map { PodcastLanguages.name($0) }.joined(separator: ", ") } ?? Localized.string("Automatic, from your listening")) {
                Button(Localized.string("Edit")) { picking = .radio }.musicButton(.secondary)
            }
        }
        MusicSettingsGroup(title: "Region", footer: "The country whose charts and catalogue Explore and Home use. It does not limit what you can search or play.") {
            MusicSettingsRow(title: "Catalogue country") {
                MusicCountryPicker(region: MusicRegionChoice.shared.region) { MusicRegionChoice.shared.set($0) }
            }
        }
        MusicSettingsGroup(title: "Interface and lyrics", footer: "Laydio's own language follows the language you set for it in the Settings app. Lyrics stay in their original script; translation and transliteration appear only when the lyrics source provides them.") {
            MusicSettingsRow(title: "App language", detail: Locale.current.localizedString(forLanguageCode: Locale.current.language.languageCode?.identifier ?? "") ?? "") {
                Button(Localized.string("Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }.musicButton(.secondary)
            }
            MusicToggleRow(title: "Show translation", isOn: Binding(get: { hub.library.settings.showTranslation }, set: { hub.library.settings.showTranslation = $0 }))
            MusicToggleRow(title: "Show romanisation", isOn: Binding(get: { hub.library.settings.showRomanisation }, set: { hub.library.settings.showRomanisation = $0 }))
        }
        .task {
            let played = hub.library.history.prefix(300).map(\.track) + hub.library.liked.prefix(300)
            inferred = MusicLanguageProfile.build(from: Array(played)).found(minCount: 3)
        }
        .sheet(item: $picking) { kind in
            switch kind {
            case .music:
                LaydioLanguageChooser(title: Localized.string("Music Languages"), chosen: Set(store.prefs.languages.compactMap { MusicLanguage(rawValue: $0) }), allowsAutomatic: false) { set in
                    store.update { $0.languages = Set(set.map(\.rawValue)) }
                }
            case .podcasts:
                LaydioPodcastLanguagesSheet().onDisappear { podcastLanguages = PodcastLanguages.chosen() }
            case .radio:
                LaydioLanguageChooser(title: Localized.string("Radio Languages"), chosen: Set((radio.library.chosenLanguages ?? []).compactMap { MusicLanguage(stated: $0) }), allowsAutomatic: true) { set in
                    radio.library.chosenLanguages = set.isEmpty ? nil : set.compactMap(\.code).sorted()
                }
            }
        }
    }
}

/// A searchable list of every language with checkmarks. Saves on Done; Cancel changes nothing. With `allowsAutomatic`, choosing none means "from my listening".
struct LaydioLanguageChooser: View {
    let title: String
    @State var chosen: Set<MusicLanguage>
    let allowsAutomatic: Bool
    let save: (Set<MusicLanguage>) -> Void
    @State private var query = ""
    @State private var expanded = false
    @Environment(\.dismiss) private var dismiss

    init(title: String, chosen: Set<MusicLanguage>, allowsAutomatic: Bool, save: @escaping (Set<MusicLanguage>) -> Void) {
        self.title = title; _chosen = State(initialValue: chosen); self.allowsAutomatic = allowsAutomatic; self.save = save
    }

    var body: some View {
        NavigationStack {
            let list = MusicLanguagePick.list(all: MusicLanguage.allCases, selected: Set(chosen.map(\.rawValue)), query: query, expanded: expanded)
            List {
                if allowsAutomatic && query.isEmpty {
                    Section { Text(Localized.string("Choose none to follow your listening and your device's languages.")).font(.footnote).foregroundStyle(ColorTokens.textSecondary) }
                        .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(list, id: \.self) { l in
                        Button { if chosen.contains(l) { chosen.remove(l) } else { chosen.insert(l) } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: l.displayName).foregroundStyle(ColorTokens.textPrimary)
                                    if let n = l.nativeName, n != l.displayName { Text(verbatim: n).font(.footnote).foregroundStyle(ColorTokens.textSecondary) }
                                }
                                Spacer()
                                if chosen.contains(l) { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(ColorTokens.accent) }
                            }
                            .frame(minHeight: MusicTokens.hitTarget).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen.contains(l) ? .isSelected : [])
                        .listRowBackground(Color.white.opacity(0.06))
                    }
                    if query.isEmpty && !expanded {
                        Button(Localized.string("Show All Languages")) { expanded = true }.listRowBackground(Color.white.opacity(0.06))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .sensoryFeedback(.selection, trigger: chosen)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(Localized.string("Find a language")))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(Localized.string("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { save(chosen); dismiss() }.fontWeight(.semibold) }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: podcasts and radio

/// Spoken audio has its own preferences: speed, skip lengths, what plays after an episode, and the podcast downloads. Music's crossfade, Automix and autoplay never apply here.
struct LaydioPodcastSettings: View {
    @State private var confirmRemove = false
    private var podcasts: PodcastsHub { .shared }
    static let speeds: [Double] = [0.8, 1.0, 1.1, 1.2, 1.5, 1.75, 2.0]
    static let skips = [10, 15, 30, 45, 60]

    var body: some View {
        let lib = podcasts.library
        MusicSettingsGroup(title: "Playback", footer: "These are the defaults; a show's own settings (from its page) win over them. Crossfade, Automix and music autoplay are never used for podcasts.") {
            MusicPickerRow(title: "Speed", selection: Binding(get: { lib.prefs.speed }, set: { lib.prefs.speed = $0 }),
                           options: Self.speeds.map { ($0, $0.formatted(.number.precision(.fractionLength(0...2))) + "×") })
            MusicPickerRow(title: "Skip back", selection: Binding(get: { lib.prefs.skipBack }, set: { lib.prefs.skipBack = $0 }),
                           options: Self.skips.map { ($0, Localized.string("%@ seconds", String($0))) })
            MusicPickerRow(title: "Skip forward", selection: Binding(get: { lib.prefs.skipForward }, set: { lib.prefs.skipForward = $0 }),
                           options: Self.skips.map { ($0, Localized.string("%@ seconds", String($0))) })
        }
        MusicSettingsGroup(title: "Downloaded episodes", footer: "Downloaded episodes play offline and are not backed up to iCloud. Removing them keeps your progress, follows and Up Next.") {
            MusicValueRow(title: "Episodes", value: "\(podcasts.downloads.saved.count)")
            MusicValueRow(title: "Space used", value: ByteCountFormatter.string(fromByteCount: podcasts.downloads.totalBytes, countStyle: .file))
            MusicButtonRow(title: "Remove all downloaded episodes", button: "Remove", role: .destructive, disabled: podcasts.downloads.saved.isEmpty) { confirmRemove = true }
        }
        .confirmationDialog(Localized.string("Remove all downloaded episodes?"), isPresented: $confirmRemove, titleVisibility: .visible) {
            Button(Localized.string("Remove Downloads"), role: .destructive) { podcasts.downloads.removeAll() }
        } message: { Text(Localized.string("They can be downloaded again. Your progress is kept.")) }
    }
}

/// Live radio's own preferences: favourites, recent stations, and the connection rules that are fixed (said, not switchable).
struct LaydioRadioSettings: View {
    @State private var confirmClear = false
    private var radio: LiveRadioHub { .shared }

    var body: some View {
        let lib = radio.library
        MusicSettingsGroup(title: "Stations", footer: "Station languages and region are set in Languages and Region. Stations come from the free Radio Browser directory; only the station you play is counted there.") {
            MusicValueRow(title: "Favourites", value: "\(lib.favourites.count)")
            MusicValueRow(title: "Recently played", value: "\(lib.recents.count)")
            MusicButtonRow(title: "Clear recently played stations", button: "Clear", disabled: lib.recents.isEmpty) { confirmClear = true }
        }
        MusicSettingsGroup(title: "Connection", footer: "A station that drops is retried a few times with growing pauses, then shown as unavailable. Live radio never crossfades or continues with music.") {
            MusicValueRow(title: "Reconnect attempts", value: "\(LiveRadioPlayer.retryDelays.count)")
        }
        .confirmationDialog(Localized.string("Clear recently played stations?"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(Localized.string("Clear"), role: .destructive) { lib.clearRecents() }
        } message: { Text(Localized.string("Favourites are kept.")) }
    }
}

// MARK: downloads

/// Music and podcast downloads, measured from what is on disk (the stores' own byte counts), with the full download list one tap away.
struct LaydioDownloadSettings: View {
    let hub: MusicHub
    let close: () -> Void

    var body: some View {
        let d = hub.downloads
        let active = d.items.filter { $0.state != .done }.count
        MusicSettingsGroup(title: "Music downloads", footer: "Downloads stay until you remove them and play from this device; clearing a cache never touches them.") {
            MusicValueRow(title: "Downloaded songs", value: "\(d.doneTracks.count)")
            MusicValueRow(title: "Space used", value: ByteCountFormatter.string(fromByteCount: d.totalBytes, countStyle: .file))
            if active > 0 { MusicValueRow(title: "In progress or waiting", value: "\(active)") }
            MusicButtonRow(title: "Manage downloads", detail: "Pause, resume, retry or remove", button: "Open") { close(); hub.nav.select(.downloads) }
        }
        MusicSettingsGroup(title: "Quality", footer: "Downloads use the audio quality chosen in Audio Quality and Effects.") {
            MusicValueRow(title: "Audio quality", value: Localized.string(MusicQualityText.title(hub.library.settings.audioQuality)))
        }
        LaydioPodcastSettings.DownloadsOnly()
    }
}

extension LaydioPodcastSettings {
    /// The podcast part of the Downloads page.
    struct DownloadsOnly: View {
        private var podcasts: PodcastsHub { .shared }
        var body: some View {
            MusicSettingsGroup(title: "Podcast downloads") {
                MusicValueRow(title: "Episodes", value: "\(podcasts.downloads.saved.count)")
                MusicValueRow(title: "Space used", value: ByteCountFormatter.string(fromByteCount: podcasts.downloads.totalBytes, countStyle: .file))
            }
        }
    }
}

// MARK: about

/// The brand above About: the app's own artwork, its name and version.
struct LaydioAboutHeader: View {
    var body: some View {
        VStack(spacing: 10) {
            LaydioBrandMark(size: 88)
            Text(verbatim: "Laydio").font(.title2.weight(.bold)).foregroundStyle(ColorTokens.textPrimary)
            Text(verbatim: MusicSettingsPage.versionText).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

/// The app's own artwork (the app icon image), with the system's icon corner.
struct LaydioBrandMark: View {
    let size: CGFloat
    var body: some View {
        Image("LaydioBrandMark").resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: size * 0.18, y: size * 0.08)
            .accessibilityHidden(true)
    }
}

#endif


/// Tints system controls (menus, sliders, links) with the accent in force below this point.
private struct LaydioTintFromAccent: ViewModifier {
    @Environment(\.laydioAccent) private var accent
    func body(content: Content) -> some View { content.tint(accent) }
}
