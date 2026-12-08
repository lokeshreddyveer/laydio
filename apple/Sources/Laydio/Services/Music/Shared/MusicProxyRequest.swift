import Foundation

struct MusicProxyRequest: Equatable, Sendable {
    var method: String
    var path: String
    var range: MusicByteRange?
}
