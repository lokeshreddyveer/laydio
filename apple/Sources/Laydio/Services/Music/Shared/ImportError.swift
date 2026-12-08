import Foundation

/// Short codes the screen words in the person's language.
enum ImportError: Error, Equatable, Sendable {
    case `private`, notSpotify, notAList, empty, spotifyChanged, unreadable, csvColumns, busy, nothingRead, gone
    case cooldown(until: Date)
    case network(String)
}
