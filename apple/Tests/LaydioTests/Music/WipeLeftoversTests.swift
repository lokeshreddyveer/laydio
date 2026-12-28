import Testing
import Foundation
@testable import Laydio

/// Song marks go with the rest when everything Music keeps is deleted.
@MainActor @Suite(.serialized) struct WipeLeftoversTests {
    @Test func songMarksAreForgottenWithTheirSavedCopy() throws {
        let suite = "marks.left.\(UUID().uuidString)"
        let defaults = try #require(TestDefaults.make(suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(try JSONEncoder().encode(["local:x": MusicTrackMark()]), forKey: MusicTrackMarkStore.key)
        let store = MusicTrackMarkStore(defaults: defaults)
        #expect(store.marks.count == 1)
        store.removeAll()
        #expect(store.marks.isEmpty && defaults.data(forKey: MusicTrackMarkStore.key) == nil)
    }
}
