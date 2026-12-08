import Foundation

enum MusicEffectError: Error, Equatable, LocalizedError, Sendable {
    case invalidValues
    case timePitchUnavailable
    case reverbUnavailable(String)
    case engineFailed(String)
    case tempoLockedInRoom

    var errorDescription: String? {
        switch self {
        case .tempoLockedInRoom: MusicEffectRoomRules.tempoLockedMessage
        case .invalidValues: "Invalid playback effect values"
        case .timePitchUnavailable: "Tempo and pitch adjustment aren't available in this build"
        case .reverbUnavailable(let why): "Reverb isn't available: \(why)"
        case .engineFailed(let why): "The audio effects could not start: \(why)"
        }
    }
}
