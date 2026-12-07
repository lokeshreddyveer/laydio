import Foundation

/// Query-string text for YouTube requests: RFC 3986 unreserved characters stay, everything else is percent-encoded.
/// (Taken from StreamSetu's `YouTubeSignature.encode`; the rest of that file descrambled stream signatures and is not part of Laydio.)
enum YouTubeURLText {
    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? value
    }
}
