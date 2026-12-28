import Foundation
import Observation

// Listening modes: a mode changes how the whole app behaves, not just what is queued. Each mode is a profile of switches that the player, the pages, the background work and the
// streaming code read. The person's own settings are never overwritten for good: what a mode changes when it starts is remembered and put back when the mode ends.

/// What a mode switches. Every other part of the app asks this, never the mode's name.
struct MusicModeProfile: Equatable, Sendable {
    var reducesMotion = false
    /// Success and info toasts are held back; errors always show.
    var quietToasts = false
    var hidesLyricsStrip = false
    var noVisualizer = false
    /// 0 means no cap.
    var visualizerFPSCap = 0
    var bypassesSignalProcessing = false
    var noFades = false
    var keepsOrder = false
    var noEndlessPlayback = false
    var forcesEndlessPlayback = false
    var privateListening = false
    var pausesBackgroundWork = false
    var lowQuality = false
    var noExtraArtwork = false
    var noPreloading = false
    var largeControls = false
    var guestsMayQueue = false
    var opensSection: MusicSection?
    var showsInformation = false
    var fullScreenArtwork = false
    var practiceTools = false
    var slowLyricsClock = false

    static func of(_ m: MusicListeningMode) -> MusicModeProfile {
        var p = MusicModeProfile()
        switch m {
        case .standard: break
        case .album: p.keepsOrder = true; p.noFades = true; p.noEndlessPlayback = true
        case .party: p.guestsMayQueue = true; p.privateListening = true
        case .study: p.reducesMotion = true; p.quietToasts = true; p.hidesLyricsStrip = true; p.noVisualizer = true
        case .roadTrip: p.largeControls = true; p.forcesEndlessPlayback = true
        case .audiophile: p.bypassesSignalProcessing = true; p.noFades = true
        case .background: p.reducesMotion = true; p.noVisualizer = true; p.slowLyricsClock = true; p.quietToasts = true
        case .batterySaving: p.reducesMotion = true; p.pausesBackgroundWork = true; p.visualizerFPSCap = 15; p.noPreloading = true
        case .dataSaving: p.lowQuality = true; p.noExtraArtwork = true; p.noPreloading = true
        case .guest: p.privateListening = true
        case .collector: p.showsInformation = true
        case .classical: p.keepsOrder = true; p.noFades = true; p.noEndlessPlayback = true
        case .radio: p.opensSection = .radio; p.noEndlessPlayback = true
        case .practice: p.practiceTools = true
        case .exhibition: p.fullScreenArtwork = true; p.reducesMotion = false
        }
        return p
    }
}

/// The current mode. Read anywhere (`MusicListeningModes.profile` needs no actor); changed through `set`.
@MainActor @Observable
final class MusicListeningModes {
    static let shared = MusicListeningModes()
    nonisolated static let key = "music.listeningMode"
    nonisolated static let backupKey = "music.listeningMode.backup"

    private(set) var mode: MusicListeningMode

    init() { mode = Self.stored }

    nonisolated static var stored: MusicListeningMode { MusicListeningMode(rawValue: UserDefaults.app.string(forKey: key) ?? "") ?? .standard }
    nonisolated static var profile: MusicModeProfile { .of(stored) }

    /// What the person had before the mode changed it, so ending the mode puts it back.
    private struct Backup: Codable { var shuffle: Bool; var endless: Bool; var privateOn: Bool; var tempo: Double; var seekBack: Int; var seekForward: Int }

    func set(_ new: MusicListeningMode, hub: MusicHub) {
        guard new != mode else { return }
        let old = MusicModeProfile.of(mode)
        if mode != .standard { restore(hub: hub, shuffle: old.keepsOrder) }
        mode = new
        UserDefaults.app.set(new.rawValue, forKey: Self.key)
        let p = MusicModeProfile.of(new)
        // The audio tap follows the new mode's rules (a mode that hides the visualizer turns it off; leaving it lets an open visualizer have its tap again).
        MusicVisualizerUse.refresh(hub)
        // After the new mode is stored, so the signal path reads the mode it now has (leaving a bypassing mode brings the effects back at once).
        if old.bypassesSignalProcessing || p.bypassesSignalProcessing { hub.player.modeChangedSignalPath() }
        guard new != .standard else { MusicDebugLog.log("mode", "back to normal"); return }
        saveBackup(hub: hub)
        MusicDebugLog.log("mode", "mode \(new.rawValue)")
        let player = hub.player
        if p.keepsOrder, player.shuffle { player.shuffle = false }
        if p.noEndlessPlayback { player.setAutoplay(false) }
        if p.forcesEndlessPlayback { player.setAutoplay(true) }
        if p.privateListening { MusicPrivateListening.shared.isOn = true }
        if p.practiceTools {
            UserDefaults.app.set(5, forKey: MusicSeekPrefs.backKey); UserDefaults.app.set(5, forKey: MusicSeekPrefs.forwardKey)
            MusicChromeState.shared.marksOpen = true
        }
        if let s = p.opensSection { hub.nav.select(s) }
        // The Credits tab carries the recording's facts (length, release, ISRC, stream details); the Info tab has no button any more.
        if p.showsInformation { MusicContextPanelState.shared.show(.credits) }
        if p.fullScreenArtwork { MusicChromeState.shared.visualizerOpen = true }
        if p.pausesBackgroundWork || p.noVisualizer { player.setVisualizer(false) }
        MusicToasts.shared.show(Localized.string("%@ mode", new.title), kind: .info)
    }

    private func saveBackup(hub: MusicHub) {
        let b = Backup(shuffle: hub.player.shuffle, endless: hub.library.settings.endlessPlayback, privateOn: MusicPrivateListening.shared.isOn, tempo: 1,
                       seekBack: UserDefaults.app.integer(forKey: MusicSeekPrefs.backKey), seekForward: UserDefaults.app.integer(forKey: MusicSeekPrefs.forwardKey))
        if let d = try? JSONEncoder().encode(b) { UserDefaults.app.set(d, forKey: Self.backupKey) }
    }

    /// `shuffle` is true only when the mode being left had turned shuffle off itself; otherwise the person's own choice stays.
    private func restore(hub: MusicHub, shuffle: Bool) {
        guard let d = UserDefaults.app.data(forKey: Self.backupKey), let b = try? JSONDecoder().decode(Backup.self, from: d) else { return }
        hub.player.setAutoplay(b.endless)
        if shuffle, hub.player.shuffle != b.shuffle { hub.player.shuffle = b.shuffle }
        MusicPrivateListening.shared.isOn = b.privateOn
        UserDefaults.app.set(b.seekBack, forKey: MusicSeekPrefs.backKey); UserDefaults.app.set(b.seekForward, forKey: MusicSeekPrefs.forwardKey)
        UserDefaults.app.removeObject(forKey: Self.backupKey)
    }
}
