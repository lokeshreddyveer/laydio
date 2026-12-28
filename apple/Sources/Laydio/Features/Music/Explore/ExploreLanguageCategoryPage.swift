import SwiftUI

// A genre, decade or year inside one language (Section 1.5.3): the language's catalogue narrowed to it. Language context only; no country filter. A genre shows the subgenres the registry verified, each opening the same page
// for the same language; a decade shows its years. Nothing here is a chart: the order is the search's, and the wording says "tagged".

struct ExploreLanguageCategoryPage: View {
    @Bindable var model: ExploreModel
    let hub: MusicHub
    let language: MusicLanguage
    let kind: ExploreCategoryKind
    let key: String

    private var category: ExploreCategory? { ExploreCategoryCatalog.category(kind, key: key, in: model.collections, registry: model.genreRegistry, earliestDecade: model.eraStart) }

    var body: some View {
        if let category {
            VStack(alignment: .leading, spacing: MusicSpace.lg) {
                if kind == .genre, let r = model.genreRegistry, let g = r.genre(key: key) {
                    let parents = r.parents(of: g), subs = r.children(of: g)
                    if !parents.isEmpty { ExploreShelf(title: Localized.string("Part of")) { pills(parents) } }
                    if !subs.isEmpty { ExploreShelf(title: Localized.string("Subgenres")) { pills(subs) } }
                }
                ExploreCatalogueSection(model: model, hub: hub, category: category, language: language)
            }
            .onAppear { model.loadCollections(); model.loadEraRange(); if kind == .genre { model.loadGenreRegistry() } }
        } else {
            ExploreShelfSkeleton().onAppear { model.loadCollections(); model.loadEraRange(); model.loadGenreRegistry() }
        }
    }

    private func pills(_ list: [ExploreGenreRegistry.Genre]) -> some View {
        MusicChipFlow(spacing: MusicSpace.sm) {
            ForEach(list, id: \.id) { g in ExplorePill(title: g.name.capitalized, active: false, opensMenu: false, link: true) { model.push(.languageCategory(language.rawValue, ExploreCategoryKind.genre.rawValue, ExploreCategoryCatalog.key(g.name))) } }
        }
    }
}

/// What a language's catalogue holds, found by asking it: the genres and the decades that have releases tagged with the language. Each answer is the first page of that genre's or decade's own page, so opening it is instant.
@MainActor @Observable final class ExploreLanguageFacets {
    private(set) var genres: [ExploreCategory] = []
    private(set) var decades: [Int] = []
    private(set) var probing = false
    /// Which specialty hubs (soundtracks, classical, traditional) have releases tagged with the language.
    private(set) var hubs: Set<String> = []
    private var started = ""
    private var task: Task<Void, Never>?
    private var run = 0

    func load(model: ExploreModel, language: MusicLanguage) {
        guard let code = ExploreScope.musicBrainzCode(for: language), started != language.rawValue + String(model.eraStart ?? 0) else { return }
        started = language.rawValue + String(model.eraStart ?? 0)
        // A new language or era replaces the run that is still asking: it is stopped and its answers dropped, so nothing from it lands in the new lists.
        task?.cancel(); run += 1
        let id = run
        genres = []; decades = []; hubs = []
        probing = true
        let now = ExploreCategoryCatalog.currentYear, start = model.eraStart ?? 1950
        let candidates = ExploreCategoryCatalog.categories(.genre, in: model.collections, registry: model.genreRegistry, earliestDecade: model.eraStart).prefix(40)
        let loader = model.catalogueLoader
        task = Task { [weak self] in
            for hubID in ["soundtracks", "classical", "traditional"] {
                guard let h = ExploreSpecialty.hub(hubID) else { continue }
                var q = ExploreCatalogueQuery(language: code); q.tags = h.tags; q.type = h.type
                let p = try? await loader(q, .albums)
                guard let self, self.run == id, !Task.isCancelled else { return }
                if let p, !p.albums.isEmpty { self.hubs.insert(hubID) }
            }
            for d in stride(from: now / 10 * 10, through: start, by: -10) {
                let p = try? await loader(ExploreCatalogueQuery(fromYear: d, toYear: min(d + 9, now), language: code), .albums)
                guard let self, self.run == id, !Task.isCancelled else { return }
                if let p, !p.albums.isEmpty { self.decades.append(d) }
            }
            for c in candidates {
                let p = try? await loader(ExploreCatalogueQuery(genre: c.name, language: code), .albums)
                guard let self, self.run == id, !Task.isCancelled else { return }
                if let p, !p.albums.isEmpty { self.genres.append(c) }
            }
            if let self, self.run == id { self.probing = false }
        }
    }
}
