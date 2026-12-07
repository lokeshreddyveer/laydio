import Foundation
import Security

struct KeychainError: Error, LocalizedError, Sendable {
    let status: OSStatus
    var errorDescription: String? {
        (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error \(status)"
    }
}

/// A credential store backed by the system Keychain.
protocol KeychainStore: CredentialStore {
    func load(ref: String, migrating: Bool) throws -> Credentials?
    /// Moves the given logins between this device's own Keychain and iCloud Keychain, and uses that mode from now on.
    func setSynchronizable(_ on: Bool, migrating refs: [String])
}

extension KeychainStore {
    func setSynchronizable(_ on: Bool, migrating refs: [String]) {}
}

/// Stores IPTV logins in the macOS Keychain. Nothing secret is written to the database or to preferences.
final class KeychainManager: KeychainStore, @unchecked Sendable {
    private let service: String
    /// macOS only, and off by default: an item belongs to Laydio alone (the system's default rule, which trusts the app that saved it), so no
    /// other application can read a login without the person's approval. A build signed with a stable identity (Developer ID or an Apple
    /// Development certificate) keeps that trust across updates; an ad-hoc build asks once after each rebuild. `true` restores the old rule
    /// (any app of this user reads without a prompt) and exists only for a caller that explicitly needs it; nothing in the app uses it.
    private let openAccess: Bool
    private let modeLock = NSLock()
    private var _synchronizable = false
    /// Logins are kept in iCloud Keychain, so they follow the person to their other devices. Off by default.
    var synchronizable: Bool { get { modeLock.withLock { _synchronizable } } set { modeLock.withLock { _synchronizable = newValue } } }
    /// While isolated (tests, automation) the credentials live under a service name of their own, so a test never reads or changes the person's real stored credentials.
    init(service: String = "com.laydio.music.credentials", openAccess: Bool = false) { self.service = TestIsolation.isIsolated ? service + ".isolated-test" : service; self.openAccess = openAccess }

    #if os(macOS)
    /// Access rule for the item: any application of this user may read it without a prompt. Laydio is distributed without a
    /// paid developer identity, so a rule naming "this app" breaks whenever the signing identity of a build differs from the
    /// one that saved the login, and the user is asked for their Keychain password again. The item still lives in the login
    /// keychain, which is locked with the user's account, and is never written anywhere else.
    private func appAccess() -> SecAccess? {
        var access: SecAccess?
        // NULL trusts only the creating app; the rule that lets any app read without a prompt is an access-control entry with
        // no application list, so create the default access and clear the list on its decrypt entry. (An empty array passed
        // to SecAccessCreate does not mean "any app": it trusts none, and every read prompts.)
        guard SecAccessCreate("Laydio login" as CFString, nil, &access) == errSecSuccess, let access else { return nil }
        var list: CFArray?
        guard SecAccessCopyACLList(access, &list) == errSecSuccess, let acls = list as? [SecACL] else { return access }
        for acl in acls {
            let auths = SecACLCopyAuthorizations(acl) as? [String] ?? []
            guard auths.contains("ACLAuthorizationDecrypt") || auths.contains("ACLAuthorizationAny") else { continue }
            var apps: CFArray?, desc: CFString?, selector = SecKeychainPromptSelector()
            guard SecACLCopyContents(acl, &apps, &desc, &selector) == errSecSuccess else { continue }
            SecACLSetContents(acl, nil, desc ?? ("Laydio login" as CFString), SecKeychainPromptSelector(rawValue: 0))
        }
        return access
    }

    private func attachAccess(_ q: inout [String: Any]) { if openAccess, !synchronizable, let access = appAccess() { q[kSecAttrAccess as String] = access } }
    /// Every item saved by an earlier build is re-created once under the current rule (Laydio only, unless `openAccess`).
    private func canRebuildAccess() -> Bool { !synchronizable }
    #else
    // iOS: items belong to this app alone and are protected by the device; no access list exists.
    private func attachAccess(_ q: inout [String: Any]) {
        // an item that syncs must be readable on the other devices too, so it cannot be tied to this one
        q[kSecAttrAccessible as String] = synchronizable ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    }
    private func canRebuildAccess() -> Bool { false }
    #endif

    /// `exact` picks one kind of item (synced or not); without it, the current mode decides, and in sync mode both are found.
    private func baseQuery(_ ref: String, exact: Bool? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: ref]
        if let exact {
            q[kSecAttrSynchronizable as String] = exact
            #if os(macOS)
            if exact { q[kSecUseDataProtectionKeychain as String] = true }       // iCloud Keychain items live in the data protection keychain
            #endif
        } else if synchronizable {
            q[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
            #if os(macOS)
            q[kSecUseDataProtectionKeychain as String] = true
            #endif
        }
        return q
    }

    func save(_ credentials: Credentials, ref: String) throws {
        let data = try JSONEncoder().encode(credentials)
        var q = baseQuery(ref)
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(q as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            q[kSecValueData as String] = data
            attachAccess(&q)
            if synchronizable { q[kSecAttrSynchronizable as String] = true }
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    // MARK: this device only

    /// Saved in this device's own Keychain even while iCloud Keychain sync is on.
    func saveLocal(_ credentials: Credentials, ref: String) throws {
        let data = try JSONEncoder().encode(credentials)
        var q = baseQuery(ref, exact: false)
        var status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            q[kSecValueData as String] = data
            #if os(iOS)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            #else
            if openAccess, !synchronizable, let access = appAccess() { q[kSecAttrAccess as String] = access }
            #endif
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func loadLocal(ref: String) throws -> Credentials? {
        var q = baseQuery(ref, exact: false)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    func deleteLocal(ref: String) throws {
        let status = SecItemDelete(baseQuery(ref, exact: false) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    func load(ref: String) throws -> Credentials? { try load(ref: ref, migrating: true) }

    func load(ref: String, migrating: Bool) throws -> Credentials? {
        var q = baseQuery(ref)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        var status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound, synchronizable {          // not moved to iCloud Keychain yet: it is still in this device's own
            var plain = baseQuery(ref, exact: false)
            plain[kSecReturnData as String] = true; plain[kSecMatchLimit as String] = kSecMatchLimitOne
            status = SecItemCopyMatching(plain as CFDictionary, &out)
        }
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw KeychainError(status: status) }
        let creds = try JSONDecoder().decode(Credentials.self, from: data)
        if migrating { migrateAccessIfNeeded(ref: ref, creds) }
        return creds
    }

    /// Logins saved by earlier builds were readable by any app of this user (v4 rule). Each is re-created once, the first time it is read, so it
    /// belongs to Laydio alone. The login is already in memory, so nothing is lost: if the new item cannot be written, the old one is written back
    /// and the move is tried again on a later read.
    private func migrateAccessIfNeeded(ref: String, _ creds: Credentials) {
        let flag = "keychainAccess.v5.\(service).\(ref)"
        guard !UserDefaults.app.bool(forKey: flag), canRebuildAccess() else { return }
        guard (try? delete(ref: ref)) != nil else { return }
        if (try? save(creds, ref: ref)) != nil { UserDefaults.app.set(true, forKey: flag); return }
        restoreAfterFailedMove(creds, ref: ref)                 // never leave the login missing
    }

    #if os(macOS)
    private func restoreAfterFailedMove(_ creds: Credentials, ref: String) {
        guard let data = try? JSONEncoder().encode(creds) else { return }
        var q = baseQuery(ref)
        q[kSecValueData as String] = data
        if let access = appAccess() { q[kSecAttrAccess as String] = access }
        SecItemAdd(q as CFDictionary, nil)
    }
    #else
    private func restoreAfterFailedMove(_ creds: Credentials, ref: String) { try? save(creds, ref: ref) }
    #endif

    func delete(ref: String) throws {
        let status = SecItemDelete(baseQuery(ref) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
        if synchronizable { SecItemDelete(baseQuery(ref, exact: false) as CFDictionary) }      // and a copy that was never moved
    }

    func setSynchronizable(_ on: Bool, migrating refs: [String]) {
        guard on != synchronizable else { return }
        let old = synchronizable
        var found: [(String, Credentials)] = []
        for r in refs { if let c = try? load(ref: r, migrating: false) { found.append((r, c)) } }
        synchronizable = on
        for (r, c) in found {
            if (try? save(c, ref: r)) != nil { SecItemDelete(baseQuery(r, exact: old) as CFDictionary) }     // remove the old kind only once the new one is saved
        }
    }
}
