import Foundation

enum MusicTagResult: Equatable, Sendable {
    case tagged
    case unsupportedFormat
    case failed(String)
}
