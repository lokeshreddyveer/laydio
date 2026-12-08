import Foundation

/// The settings that outlive a track: tempo, pitch and reverb are global to the player and last for the session only.
enum MusicEffectRoomRules {
    static let tempoLockedMessage = "Tempo cannot be changed during shared listening"
}
