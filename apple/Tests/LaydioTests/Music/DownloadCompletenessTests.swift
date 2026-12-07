import Testing
@testable import Laydio

struct DownloadCompletenessTests {
    @Test func onlyAWholeFileCountsAsFinished() {
        #expect(MusicDownloadBridge.completeDownload(size: 5_000_000, expected: 5_000_000, encoded: false))
        #expect(!MusicDownloadBridge.completeDownload(size: 4_200_000, expected: 5_000_000, encoded: false), "cut short")
        #expect(!MusicDownloadBridge.completeDownload(size: 0, expected: -1, encoded: false), "empty")
        #expect(MusicDownloadBridge.completeDownload(size: 5_000_000, expected: -1, encoded: false), "no length announced")
        #expect(MusicDownloadBridge.completeDownload(size: 5_000_000, expected: 1_200_000, encoded: true), "compressed: the length is of the compressed bytes")
    }
}
