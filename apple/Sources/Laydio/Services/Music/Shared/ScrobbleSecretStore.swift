import Foundation

/// Where a scrobbling service keeps the person's own secrets. The real one is the Keychain; tests use memory.
protocol ScrobbleSecretStore: Sendable {
    func read(_ account: String) -> String?
    func write(_ value: String, account: String)
    func remove(_ account: String)
}
