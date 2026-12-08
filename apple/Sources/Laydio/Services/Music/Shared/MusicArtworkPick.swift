import Foundation

extension MusicArtworkService {
    /// The smallest thumbnail that has at least `neededPixels` on its width, else the largest. Thumbnails with no stated width are used only when nothing states one.
    nonisolated static func pickThumbnail(_ thumbs: [MusicThumbnail], neededPixels: Int) -> String? {
        if let better = MusicCatalogArtwork.upgrade(thumbs, neededPixels: neededPixels) { return better }
        let known = thumbs.filter { $0.width > 0 }.sorted { $0.width < $1.width }
        if let fit = known.first(where: { $0.width >= neededPixels }) ?? known.last { return fit.url }
        return thumbs.last?.url
    }
}
