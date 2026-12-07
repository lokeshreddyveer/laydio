import Foundation
@testable import Laydio

enum ArtworkTestGraph { static func make() -> any MusicGraphStoring { MusicInMemoryGraph() } }
