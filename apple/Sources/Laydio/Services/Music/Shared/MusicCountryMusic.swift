import Foundation

/// Which languages a country's block shows. Pure.
enum MusicCountryMusic {
    /// A country's languages for the chips and shelves: its main languages in order of how many speak them, never the Latin-script stand-in.
    static func languages(region: String, chips: Int = 10) -> [MusicLanguage] {
        guard !region.isEmpty else { return [] }
        var seen = Set<MusicLanguage>()
        return MusicLanguageCatalog.languages(ofCountry: region).filter { $0 != .latin && seen.insert($0).inserted }.prefix(chips).map { $0 }
    }

    /// How many of them get shelves of their own (the rest are a tap away on their chip).
    static let shelfCount = 3

    /// The Explore language tiles with the country's own languages first, each once.
    static func leading(_ tiles: [MusicCategory], region: String) -> [MusicCategory] {
        let own = languages(region: region, chips: 12).map { l in
            tiles.first { $0.language == l } ?? MusicCategory(name: l.displayName, kind: .language, target: .search(MusicCategoryCatalogue.languageQuery(l.englishName)), language: l, stableName: l.englishName)
        }
        guard !own.isEmpty else { return tiles }
        let ids = Set(own.map(\.id))
        return own + tiles.filter { !ids.contains($0.id) }
    }
}
