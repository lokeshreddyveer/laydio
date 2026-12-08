import Foundation

/// A quick filter and a source filter. Remembered per tab, so leaving the page and coming back finds the same view.
struct MusicLibraryFilterState: Codable, Equatable, Sendable {
    var query = ""
    /// A provider id (`local`, `youtube`, ...); nil means every source.
    var source: String?
    /// The view of the tab chosen with its scope row (Following, Downloaded, ...), by stored name; nil means All. Old saved filters decode without it.
    var scope: String?

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isActive: Bool { !trimmedQuery.isEmpty || source != nil || scope != nil }
    /// Every word of the query, folded for comparison.
    var terms: [String] {
        MusicLibraryEngine.fold(trimmedQuery).split(whereSeparator: \.isWhitespace).map(String.init)
    }
}
