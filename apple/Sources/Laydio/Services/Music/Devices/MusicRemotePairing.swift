import Foundation
import CryptoKit
import Observation
import Security
import Network

// Pairing and session crypto. The 6-digit code is low in entropy, so it is never put on the wire and never checked by comparison: both
// sides run CPace (a password-authenticated key exchange, see MusicPake) with it, and the code is right only if the first sealed message
// opens. Someone who watches or answers the handshake learns nothing they can test offline: a guesser gets exactly one try per connection,
// and the host counts every failed try.

enum MusicRemoteHandshake {
    enum Mode: String, Codable, Sendable { case pair, session }

    struct Keys: Sendable {
        let controllerToHost: SymmetricKey
        let hostToController: SymmetricKey
        /// Long-term key both sides keep after a first pairing. Unused for later sessions.
        let pairKey: SymmetricKey
    }

    static func randomNonce() -> Data { Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }) }

    static func label(_ mode: Mode) -> String { "laydio-remote-v2-\(mode.rawValue)" }

    /// One side of the password-authenticated exchange. `secret` is the pairing code (pair mode) or the stored pair key (session mode).
    static func exchange(mode: Mode, secret: Data, controllerID: String, hostID: String, controllerNonce: Data, hostNonce: Data) throws -> MusicPake.Exchange {
        let c = MusicPake.context(label: label(mode), initiatorID: controllerID, responderID: hostID, initiatorNonce: controllerNonce, responderNonce: hostNonce)
        do { return try MusicPake.Exchange(prs: secret, ci: c.ci, sid: c.sid) } catch { throw MusicRemoteError.authenticationFailed }
    }

    /// The keys once both shares are known. `controller` says which side is asking.
    /// `ownName` and `peerName` are the display names each side announced in its hello. They ride in the exchange's associated data,
    /// so a name changed on the way makes the keys differ and the handshake fails.
    static func keys(_ exchange: MusicPake.Exchange, peerShare: Data, mode: Mode, controller: Bool, ownName: String = "", peerName: String = "") throws -> Keys {
        let isk: Data
        do { isk = try exchange.sessionKey(peerShare: peerShare, ownAssociated: Data(ownName.utf8), peerAssociated: Data(peerName.utf8), initiator: controller) } catch { throw MusicRemoteError.authenticationFailed }
        let k = MusicPake.keys(from: isk, label: label(mode))
        return Keys(controllerToHost: k.initiatorToResponder, hostToController: k.responderToInitiator, pairKey: k.longTerm)
    }
}

private extension UInt16 {
    var bigEndianBytes: [UInt8] { [UInt8(self >> 8), UInt8(self & 0xff)] }
}

/// Seals frames with ChaCha20-Poly1305. The nonce is a per-direction counter that is never sent, so a replayed, dropped or reordered
/// frame fails to open.
struct MusicRemoteSealer: Sendable {
    private let key: SymmetricKey
    private var counter: UInt64 = 0
    init(key: SymmetricKey) { self.key = key }

    private func nonce() throws -> ChaChaPoly.Nonce {
        var bytes = Data(count: 4)
        withUnsafeBytes(of: counter.bigEndian) { bytes.append(contentsOf: $0) }
        return try ChaChaPoly.Nonce(data: bytes)
    }

    mutating func seal(_ plain: Data) throws -> Data {
        let box = try ChaChaPoly.seal(plain, using: key, nonce: nonce())
        counter += 1
        return box.ciphertext + box.tag
    }

    mutating func open(_ sealed: Data) throws -> Data {
        guard sealed.count > 16 else { throw MusicRemoteError.authenticationFailed }
        do {
            let box = try ChaChaPoly.SealedBox(nonce: nonce(), ciphertext: sealed.dropLast(16), tag: sealed.suffix(16))
            let plain = try ChaChaPoly.open(box, using: key)
            counter += 1
            return plain
        } catch { throw MusicRemoteError.authenticationFailed }
    }
}

// MARK: Pairing code lifetime

/// The one-time code on the host: valid for two minutes, single use, and five wrong tries lock pairing for ten minutes.
struct MusicPairingGuard: Sendable {
    static let codeLifetime: TimeInterval = 120
    static let maxFailures = 5
    static let lockDuration: TimeInterval = 600

    private(set) var code: String?
    private(set) var expiresAt: Date?
    private(set) var failures = 0
    private(set) var lockedUntil: Date?

    static func randomCode() -> String {
        String(format: "%06d", Int.random(in: 0..<1_000_000))
    }

    func isLocked(now: Date) -> Bool { lockedUntil.map { now < $0 } ?? false }

    func lockRemaining(now: Date) -> TimeInterval { max(0, lockedUntil?.timeIntervalSince(now) ?? 0) }

    /// The code, only while it is still valid.
    func activeCode(now: Date) -> String? {
        guard !isLocked(now: now), let code, let expiresAt, now < expiresAt else { return nil }
        return code
    }

    /// Starts a new code. Refused (nil) while locked.
    @discardableResult
    mutating func issue(now: Date, code: String = MusicPairingGuard.randomCode()) -> String? {
        refresh(now: now)
        guard !isLocked(now: now) else { return nil }
        self.code = code
        self.expiresAt = now.addingTimeInterval(Self.codeLifetime)
        return code
    }

    /// Counts a wrong try. The fifth one locks pairing and throws the code away.
    mutating func recordFailure(now: Date) {
        refresh(now: now)
        failures += 1
        if failures >= Self.maxFailures {
            lockedUntil = now.addingTimeInterval(Self.lockDuration)
            failures = 0
            cancel()
        }
    }

    /// A correct code is good once.
    mutating func recordSuccess() { cancel(); failures = 0 }

    mutating func cancel() { code = nil; expiresAt = nil }

    /// Clears an elapsed lock or an elapsed code.
    mutating func refresh(now: Date) {
        if let l = lockedUntil, now >= l { lockedUntil = nil; failures = 0 }
        if let e = expiresAt, now >= e { cancel() }
    }
}

// MARK: Paired devices

struct MusicPairedDevice: Codable, Hashable, Identifiable, Sendable {
    enum Role: String, Codable, Sendable {
        /// This device may control me.
        case controller
        /// I may control this device.
        case host
    }
    var deviceID: String
    var name: String
    var role: Role
    var key: Data
    var pairedAt: Date
    /// The protocol the key was made under. A record without one comes from the first protocol, whose keys can be guessed offline by someone who watched the pairing, so it is dropped and the devices pair again.
    var protocolVersion: Int? = nil
    var id: String { role.rawValue + ":" + deviceID }
}

/// Where the keys live. The real one is the Keychain; tests use memory.
protocol MusicRemoteSecretStore: AnyObject, Sendable {
    func read(_ account: String) -> Data?
    func write(_ account: String, _ data: Data)
    func delete(_ account: String)
}

final class MusicRemoteMemoryStore: MusicRemoteSecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    init() {}
    func read(_ account: String) -> Data? { lock.lock(); defer { lock.unlock() }; return items[account] }
    func write(_ account: String, _ data: Data) { lock.lock(); items[account] = data; lock.unlock() }
    func delete(_ account: String) { lock.lock(); items[account] = nil; lock.unlock() }
}

/// The device keys and the paired list, in the Keychain under the Music service name.
final class MusicRemoteKeychain: MusicRemoteSecretStore, @unchecked Sendable {
    init() {}
    func read(_ account: String) -> Data? { MusicKeychain.shared.readData(account) }
    func write(_ account: String, _ data: Data) { MusicKeychain.shared.writeData(account, data) }
    func delete(_ account: String) { MusicKeychain.shared.remove(account) }
}

/// The paired list. Revoking removes the key at once and tells the host to hang up on that device.
@MainActor @Observable
final class MusicPairedDevices {
    private(set) var devices: [MusicPairedDevice] = []
    @ObservationIgnored private let store: any MusicRemoteSecretStore
    @ObservationIgnored var onRevoked: (@MainActor (MusicPairedDevice) -> Void)?
    private static let listAccount = "remote-paired-devices"
    private static let identityAccount = "remote-device-id"

    init(store: any MusicRemoteSecretStore = MusicRemoteKeychain()) {
        self.store = store
        if let data = store.read(Self.listAccount), let list = try? JSONDecoder().decode([MusicPairedDevice].self, from: data) {
            devices = list.filter { ($0.protocolVersion ?? 1) >= MusicRemoteLimits.version }
            if devices.count != list.count { persist() }
        }
    }

    /// A random id for this device, made once and kept. It identifies the device to its own paired peers and nothing else.
    var ownDeviceID: String {
        if let d = store.read(Self.identityAccount), let s = String(data: d, encoding: .utf8), !s.isEmpty { return s }
        let id = UUID().uuidString
        store.write(Self.identityAccount, Data(id.utf8))
        return id
    }

    var controllers: [MusicPairedDevice] { devices.filter { $0.role == .controller } }
    var hosts: [MusicPairedDevice] { devices.filter { $0.role == .host } }

    func record(_ deviceID: String, role: MusicPairedDevice.Role) -> MusicPairedDevice? {
        devices.first { $0.deviceID == deviceID && $0.role == role }
    }

    func add(deviceID: String, name: String, role: MusicPairedDevice.Role, key: Data, now: Date = Date()) {
        devices.removeAll { $0.deviceID == deviceID && $0.role == role }
        devices.append(MusicPairedDevice(deviceID: deviceID, name: MusicRemoteSanitizer.text(name).prefix(MusicRemoteLimits.maxName).description, role: role, key: key, pairedAt: now, protocolVersion: MusicRemoteLimits.version))
        persist()
    }

    func revoke(_ d: MusicPairedDevice) {
        devices.removeAll { $0.id == d.id }
        persist()
        onRevoked?(d)
    }

    func revokeAll() {
        let old = devices
        devices = []
        persist()
        old.forEach { onRevoked?($0) }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(devices) { store.write(Self.listAccount, data) }
    }
}

// MARK: Handshake limits

/// Bounds what an unauthenticated neighbour can hold: a few unfinished handshakes at a time and a few new connections in a short while,
/// each counted per network address. A device that is already trusted is not slowed by this, because a handshake that finishes is released.
struct MusicHandshakeGate: Sendable {
    static let perAddressOpen = 2
    static let perAddressArrivals = 8
    static let window: TimeInterval = 10
    /// How many different addresses are remembered at once; the oldest are dropped, so the table cannot grow without bound.
    static let tracked = 256

    private var open: [String: Int] = [:]
    private var arrivals: [String: [TimeInterval]] = [:]
    private var order: [String] = []

    /// True when this connection may start a handshake. Every true must be matched by one `release`.
    mutating func admit(address: String, now: TimeInterval) -> Bool {
        var times = (arrivals[address] ?? []).filter { now - $0 < Self.window }
        guard times.count < Self.perAddressArrivals, (open[address] ?? 0) < Self.perAddressOpen else { arrivals[address] = times; return false }
        times.append(now)
        arrivals[address] = times
        open[address, default: 0] += 1
        remember(address)
        return true
    }

    mutating func release(address: String) {
        guard let n = open[address] else { return }
        if n <= 1 { open[address] = nil } else { open[address] = n - 1 }
    }

    private mutating func remember(_ address: String) {
        order.removeAll { $0 == address }
        order.append(address)
        while order.count > Self.tracked {
            let old = order.removeFirst()
            if (open[old] ?? 0) == 0 { arrivals[old] = nil; open[old] = nil } else { order.append(old); break }
        }
    }

    var openCount: Int { open.values.reduce(0, +) }

    /// Whether a new connection fits: unfinished handshakes and established sessions each have their own budget, so idle sockets cannot crowd out real ones.
    static func hasRoom(handshaking: Int, established: Int, maxHandshakes: Int, maxEstablished: Int) -> Bool {
        handshaking < maxHandshakes && established < maxEstablished
    }
}

enum MusicRemoteAddressKey {
    /// The peer's address without a port or interface scope, or nil when it is not an IP address.
    static func of(_ endpoint: NWEndpoint?) -> String? {
        guard case .hostPort(let host, _)? = endpoint else { return nil }
        let text = "\(host)"
        return text.split(separator: "%").first.map(String.init)
    }
}
