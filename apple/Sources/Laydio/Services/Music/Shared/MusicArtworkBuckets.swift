import Foundation

/// The pixel sizes covers are stored at, so one download serves every row and card that needs "about this big".
enum MusicArtworkBuckets {
    static let sizes = [64, 128, 256, 512, 1024]

    /// The smallest bucket that holds `pixels`, or the largest one.
    static func bucket(forPixels pixels: Int) -> Int {
        sizes.first { $0 >= pixels } ?? sizes[sizes.count - 1]
    }

    /// The file name for a cover at a bucket: a hash of the address, so no cover address appears on disk.
    static func fileName(url: String, bucket: Int) -> String {
        return MusicHash.sha256(url) + "-\(bucket)"
    }
}
