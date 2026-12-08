import Foundation

/// One chart a person can open: a place and the source that gives its songs.
struct ExploreFeaturedChart: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var source: String
    var region: String
    var provider: String
}
