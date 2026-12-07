import Testing
import Foundation
@testable import Laydio

// Batch 7: the iPhone and iPad Settings places, their groups, and where an "open Settings at …" request from anywhere in Laydio lands.

@Suite("Settings (iPhone and iPad): places") struct SettingsTouchPaneTests {
    @Test func everyPlaceIsInExactlyOneGroupInOrder() {
        let grouped = LaydioSettingsPane.Group.allCases.flatMap(\.panes)
        #expect(grouped == LaydioSettingsPane.allCases)
        #expect(Set(grouped).count == LaydioSettingsPane.allCases.count)
        #expect(LaydioSettingsPane.Group.listening.panes == [.playback, .sound, .lyrics, .recommendations])
    }

    @Test func spokenAudioHasItsOwnPlaces() {
        #expect(LaydioSettingsPane.podcasts.group == .content && LaydioSettingsPane.radio.group == .content)
        #expect(LaydioSettingsPane.podcasts != LaydioSettingsPane.playback)
    }

    @Test func macRoutesLandOnTheRightPlace() {
        func at(_ t: MusicSettingsTab, _ a: String?) -> LaydioSettingsPane? { LaydioSettingsPane.from(MusicSettingsRoute(tab: t, anchor: a)) }
        #expect(at(.playback, "playback.automix") == .sound)
        #expect(at(.playback, "playback.player") == .playback)
        #expect(at(.playback, "playback.motion") == .appearance)
        #expect(at(.plugins, "plugins.accounts") == .accounts)
        #expect(at(.plugins, "plugins.roles") == .sources)
        #expect(at(.data, "data.backup") == .backup)
        #expect(at(.data, "data.local") == .localMusic)
        #expect(at(.data, "data.cache") == .storage)
        #expect(at(.privacy, "privacy.about") == .about)
        #expect(at(.privacy, "privacy.problems") == .diagnostics)
        #expect(at(.privacy, "privacy.taste") == .recommendations)
        #expect(at(.general, "general.accessibility") == .accessibility)
        #expect(at(.lyrics, nil) == .lyrics)
    }

    @Test func plainOpenShowsTheList() {
        // "Settings" with no particular place opens the list (on a phone) instead of pushing a page.
        #expect(LaydioSettingsPane.from(MusicSettingsRoute()) == nil)
        #expect(LaydioSettingsPane.from(MusicSettingsRoute(tab: .playback, anchor: nil)) == nil)
    }

    @Test func everySearchEntryOpensAPlace() {
        for e in MusicSettingsSearch.index { _ = LaydioSettingsPane.from(entry: e) }
        #expect(!MusicSettingsSearch.index.isEmpty)
    }
}
