import Foundation

struct ScrobbleKeychainStore: ScrobbleSecretStore {
    static let service = MusicKeychain.service
    func read(_ account: String) -> String? { MusicKeychain.shared.read(account) }
    func write(_ value: String, account: String) { MusicKeychain.shared.write(account, value) }
    func remove(_ account: String) { MusicKeychain.shared.remove(account) }
}
