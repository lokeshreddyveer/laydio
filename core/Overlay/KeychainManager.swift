import Foundation

/// Where the platform keeps secrets: Android wraps Keystore-encrypted storage, Windows uses DPAPI / the Credential Locker.
protocol PlatformSecretStore: Sendable {
    func read(_ key: String) -> Data?
    func write(_ key: String, _ value: Data) -> Bool
    func remove(_ key: String)
}

/// Used until the host sets a real store. Memory only: a secret is never written to disk unprotected.
final class MemorySecretStore: PlatformSecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    func read(_ key: String) -> Data? { lock.withLock { items[key] } }
    func write(_ key: String, _ value: Data) -> Bool { lock.withLock { items[key] = value }; return true }
    func remove(_ key: String) { lock.withLock { _ = items.removeValue(forKey: key) } }
}

struct KeychainError: Error, LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

protocol KeychainStore: CredentialStore {
    func load(ref: String, migrating: Bool) throws -> Credentials?
    func setSynchronizable(_ on: Bool, migrating refs: [String])
}

/// Portable stand-in for the Apple Keychain wrapper, with the same calls.
final class KeychainManager: KeychainStore, @unchecked Sendable {
    nonisolated(unsafe) static var backing: any PlatformSecretStore = MemorySecretStore()
    private let service: String

    init(service: String = "com.laydio.music.credentials", openAccess: Bool = false) { self.service = service }

    private func key(_ ref: String) -> String { service + "/" + ref }

    func save(_ credentials: Credentials, ref: String) throws {
        let data = try JSONEncoder().encode(credentials)
        guard Self.backing.write(key(ref), data) else { throw KeychainError(message: "The secret could not be saved.") }
    }
    func saveLocal(_ credentials: Credentials, ref: String) throws { try save(credentials, ref: ref) }
    func load(ref: String) throws -> Credentials? { try Self.backing.read(key(ref)).map { try JSONDecoder().decode(Credentials.self, from: $0) } }
    func loadLocal(ref: String) throws -> Credentials? { try load(ref: ref) }
    func load(ref: String, migrating: Bool) throws -> Credentials? { try load(ref: ref) }
    func delete(ref: String) throws { Self.backing.remove(key(ref)) }
    func deleteLocal(ref: String) throws { try delete(ref: ref) }
    func setSynchronizable(_ on: Bool, migrating refs: [String]) {}
}
