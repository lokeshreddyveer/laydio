import Foundation

enum MusicLibraryViewMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case grid, list, compact, table
    var id: String { rawValue }
    var title: String {
        switch self {
        case .grid: Localized.string("Grid")
        case .list: Localized.string("List")
        case .compact: Localized.string("Compact list")
        case .table: Localized.string("Table")
        }
    }
    var symbol: String {
        switch self { case .grid: "square.grid.2x2"; case .list: "list.bullet"; case .compact: "list.dash"; case .table: "tablecells" }
    }
}
