/// The Apple app's recommender reads its history from the app hub; the engine host does not feed it yet, so these do nothing.
final class MusicRecommenderRuntime: Sendable {
    static let shared = MusicRecommenderRuntime()
    func resetAffinity() async {}
    func historyChanged() async {}
}
