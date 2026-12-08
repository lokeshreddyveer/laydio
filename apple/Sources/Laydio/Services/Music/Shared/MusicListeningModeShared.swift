import Foundation

enum MusicListeningMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case standard, album, party, study, roadTrip, audiophile, background, batterySaving, dataSaving, guest, collector, classical, radio, practice, exhibition
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: Localized.string("Normal")
        case .album: Localized.string("Album experience")
        case .party: Localized.string("Party")
        case .study: Localized.string("Study")
        case .roadTrip: Localized.string("Road trip")
        case .audiophile: Localized.string("Audiophile")
        case .background: Localized.string("Background")
        case .batterySaving: Localized.string("Battery saving")
        case .dataSaving: Localized.string("Data saving")
        case .guest: Localized.string("Guest listening")
        case .collector: Localized.string("Collector")
        case .classical: Localized.string("Classical")
        case .radio: Localized.string("Radio")
        case .practice: Localized.string("Practice")
        case .exhibition: Localized.string("Exhibition")
        }
    }

    var detail: String {
        switch self {
        case .standard: Localized.string("Everything as you set it.")
        case .album: Localized.string("Albums play in their own order, gapless, with no shuffle, no fades and no endless playback after them.")
        case .party: Localized.string("Guests in a Listen Together room may add songs. Your own taste is not changed by what they pick.")
        case .study: Localized.string("Less to look at: no motion, no pop-ups, no lyrics strip and no visualizer.")
        case .roadTrip: Localized.string("Large simple controls, endless playback on, and the best use of downloaded songs when the signal drops.")
        case .audiophile: Localized.string("The signal is left alone: no equalizer, effects, volume levelling or fades.")
        case .background: Localized.string("The screen does as little as possible while music plays: no animation, no visualizer, a slow lyrics clock.")
        case .batterySaving: Localized.string("Optional background work (sound analysis, filling in details) waits, animations are off and the visualizer draws less.")
        case .dataSaving: Localized.string("Lower audio quality, smaller pictures, no moving artwork and no pre-loading of extra songs.")
        case .guest: Localized.string("What is played is not counted: no history, no scrobbles, and your recommendations stay as they are.")
        case .collector: Localized.string("Details first: the side panel opens on Song Information with credits and release facts.")
        case .classical: Localized.string("Played in order, gapless, by whole works, with composer and work shown first.")
        case .radio: Localized.string("Opens Radio, turns off endless song playback and keeps live station details in front.")
        case .practice: Localized.string("Section controls: loops, bookmarks, small skips and slower playback are one tap away.")
        case .exhibition: Localized.string("Full-screen artwork with the visualizer, for showing music rather than choosing it.")
        }
    }

    var symbol: String {
        switch self {
        case .standard: "slider.horizontal.3"; case .album: "square.stack"; case .party: "party.popper"; case .study: "book"; case .roadTrip: "car"
        case .audiophile: "waveform.badge.magnifyingglass"; case .background: "moon"; case .batterySaving: "battery.50"; case .dataSaving: "antenna.radiowaves.left.and.right.slash"
        case .guest: "person.crop.circle.badge.questionmark"; case .collector: "list.bullet.rectangle"; case .classical: "music.quarternote.3"; case .radio: "dot.radiowaves.left.and.right"
        case .practice: "metronome"; case .exhibition: "photo.artframe"
        }
    }
}
