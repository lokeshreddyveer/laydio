import Foundation
import Network
import CryptoKit
import Observation

// This device as the one being controlled. Nothing listens or advertises until `start()` is called, and `start()` is called only when the
// person switches "Allow other devices to control this one" on. Every command needs a session that proved a paired key or the live code.

@MainActor
private final class HostSession {
    enum Phase { case hello, share, auth, active }
    let transport: MusicRemoteTransport
    var phase = Phase.hello
    var mode = MusicRemoteHandshake.Mode.session
    var peerID = ""
    var peerName = ""
    var codeUsed: String?
    var exchange: MusicPake.Exchange?
    var controllerNonce = Data()
    var address = ""
    var holdsSlot = false
    var startedAt = Date()
    var pairKey: Data?
    var sealer: MusicRemoteSealer?
    var opener: MusicRemoteSealer?
    var limiter = MusicRemoteRateLimiter()
    var violations = 0
    var lastSent: MusicRemoteState?
    var timeout: Task<Void, Never>?
    init(transport: MusicRemoteTransport) { self.transport = transport }
}

@MainActor @Observable
final class MusicRemoteHost {
    private(set) var isRunning = false
    private(set) var error: String?
    /// The code to show, only while it is valid.
    private(set) var pairingCode: String?
    private(set) var pairingExpiresAt: Date?
    private(set) var pairingLockedUntil: Date?
    /// Names of the controllers connected right now.
    private(set) var connectedNames: [String] = []

    @ObservationIgnored private let deviceID: @MainActor () -> String
    @ObservationIgnored private let deviceName: String
    @ObservationIgnored private let paired: MusicPairedDevices
    @ObservationIgnored private weak var player: (any MusicRemoteControllable)?
    @ObservationIgnored private let clock: @MainActor () -> Date
    @ObservationIgnored private var listener: NWListener?
    /// Tests listen on the loopback interface only and do not advertise; the port they connect to is read here once the listener is ready.
    @ObservationIgnored var loopbackOnly = false
    /// Tests hold the last handshake message of every connection here, so several can be let through together, as happens on a busy network.
    @ObservationIgnored var holdAuthFrames = false
    @ObservationIgnored private var heldAuth: [(frame: Data, session: HostSession)] = []
    @ObservationIgnored private(set) var listeningPort: UInt16?
    @ObservationIgnored private var sessions: [ObjectIdentifier: HostSession] = [:]
    @ObservationIgnored private var pairing = MusicPairingGuard()
    @ObservationIgnored private var gate = MusicHandshakeGate()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var codeTimer: Task<Void, Never>?
    private static let maxSessions = 4
    private static let maxHandshakes = 4
    private static let handshakeSeconds: UInt64 = 10

    init(deviceID: @escaping @MainActor () -> String, deviceName: String, paired: MusicPairedDevices,
         player: any MusicRemoteControllable, clock: @escaping @MainActor () -> Date = { Date() }) {
        self.deviceID = deviceID; self.deviceName = deviceName; self.paired = paired; self.player = player; self.clock = clock
    }

    // MARK: lifecycle

    func start() {
        guard listener == nil else { return }
        error = nil
        do {
            let params = MusicRemoteNetwork.tcpParameters()
            if loopbackOnly { params.requiredInterfaceType = .loopback }
            let l = try NWListener(using: params)
            if !loopbackOnly { l.service = NWListener.Service(name: deviceName, type: MusicRemoteLimits.serviceType, domain: nil,
                                           txtRecord: NWTXTRecord(["id": deviceID(), "v": String(MusicRemoteLimits.version)])) }
            l.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection) }
            }
            l.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if case .ready = state { self.listeningPort = l.port?.rawValue }
                    if case .failed = state {
                        self.error = "This device could not start listening. Check that Local Network access is allowed in System Settings."
                        self.stop()
                    }
                }
            }
            listener = l
            isRunning = true
            l.start(queue: .main)
        } catch {
            self.error = "This device could not start listening."
        }
    }

    /// Stops listening and advertising, hangs up on every controller and throws away any pairing code.
    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        closePairing()
        for s in sessions.values { s.transport.close(nil) }
        sessions.removeAll()
        publishConnected()
        ticker?.cancel(); ticker = nil
    }

    func disconnect(deviceID: String) {
        for s in sessions.values where s.peerID == deviceID { s.transport.close(nil) }
    }

    // MARK: pairing

    /// Shows a fresh code. Refused while pairing is locked.
    func openPairing() {
        guard isRunning else { return }
        pairing.issue(now: clock())
        publishPairing()
        codeTimer?.cancel()
        codeTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(MusicPairingGuard.codeLifetime * 1_000_000_000) + 200_000_000)
            guard !Task.isCancelled else { return }
            self?.refreshPairing()
        }
    }

    func closePairing() {
        pairing.cancel()
        codeTimer?.cancel(); codeTimer = nil
        publishPairing()
    }

    func refreshPairing() {
        pairing.refresh(now: clock())
        publishPairing()
    }

    private func publishPairing() {
        let now = clock()
        pairingCode = pairing.activeCode(now: now)
        pairingExpiresAt = pairingCode == nil ? nil : pairing.expiresAt
        pairingLockedUntil = pairing.isLocked(now: now) ? pairing.lockedUntil : nil
    }

    private func publishConnected() {
        connectedNames = sessions.values.filter { $0.phase == .active }.map(\.peerName).sorted()
    }

    // MARK: connections

    private func accept(_ connection: NWConnection) {
        // Connections that have not finished the handshake have their own small budget, so idle sockets cannot take the seats of established sessions.
        // Someone on the same network who keeps that budget full (two sockets per address, over IPv4 and IPv6) can still stop new connections; sessions already open are not affected.
        let open = sessions.values.filter { $0.phase != .active }.count
        guard isRunning, MusicHandshakeGate.hasRoom(handshaking: open, established: sessions.count - open, maxHandshakes: Self.maxHandshakes, maxEstablished: Self.maxSessions) else { connection.cancel(); return }
        let address = MusicRemoteAddressKey.of(connection.endpoint) ?? "unknown"
        guard gate.admit(address: address, now: ProcessInfo.processInfo.systemUptime) else { connection.cancel(); return }
        let transport = MusicRemoteTransport(connection: connection)
        let session = HostSession(transport: transport)
        session.address = address
        session.holdsSlot = true
        session.startedAt = clock()
        let key = ObjectIdentifier(session)
        sessions[key] = session
        transport.onFrame = { [weak self, weak session] frame in
            guard let self, let session else { return }
            self.handle(frame, in: session)
        }
        transport.onClosed = { [weak self, weak session] _ in
            guard let self, let session else { return }
            session.timeout?.cancel()
            self.releaseSlot(session)
            self.sessions[ObjectIdentifier(session)] = nil
            self.publishConnected()
        }
        session.timeout = Task { [weak session] in
            try? await Task.sleep(nanoseconds: Self.handshakeSeconds * 1_000_000_000)
            if let session, session.phase != .active { session.transport.close(.timedOut) }
        }
        transport.start()
    }

    private func handle(_ frame: Data, in s: HostSession) {
        switch s.phase {
        case .hello: handleHello(frame, s)
        case .share: handleShare(frame, s)
        case .auth:
            if holdAuthFrames { heldAuth.append((frame, s)) } else { handleAuth(frame, s) }
        case .active: handleActive(frame, s)
        }
    }

    /// Lets the held handshakes finish, one after the other, in the order they arrived.
    func releaseHeldAuth() {
        holdAuthFrames = false
        let held = heldAuth
        heldAuth = []
        for h in held where sessions[ObjectIdentifier(h.session)] != nil && h.session.phase == .auth { handleAuth(h.frame, h.session) }
    }

    private func releaseSlot(_ s: HostSession) {
        guard s.holdsSlot else { return }
        s.holdsSlot = false
        gate.release(address: s.address)
    }

    private func refuse(_ s: HostSession, _ e: MusicRemoteError) {
        if let data = try? JSONEncoder().encode(MusicRemoteHello.refusal(e, mode: s.mode)) { s.transport.send(data) }
        s.transport.close(e)
    }

    private func handleHello(_ frame: Data, _ s: HostSession) {
        let hello: MusicRemoteHello
        do { hello = try MusicRemoteHello.decode(frame) } catch MusicRemoteError.unsupportedVersion {
            // A device that speaks the earlier version is told to update, in words it can show, and nothing else is ever sent to it.
            s.transport.send(MusicRemoteHello.refusalForVersionOne())
            s.transport.close(.unsupportedVersion)
            return
        } catch { s.transport.close(.malformed("hello")); return }
        guard hello.error == nil, hello.publicKey.isEmpty else { s.transport.close(.malformed("hello")); return }
        let now = clock()
        pairing.refresh(now: now); publishPairing()
        s.mode = hello.mode; s.peerID = hello.deviceID; s.peerName = hello.name
        let secret: Data
        switch hello.mode {
        case .session:
            guard let record = paired.record(hello.deviceID, role: .controller) else { refuse(s, .notPaired); return }
            secret = record.key
        case .pair:
            if pairing.isLocked(now: now) { refuse(s, .locked); return }
            guard let code = pairing.activeCode(now: now) else { refuse(s, .pairingClosed); return }
            s.codeUsed = code
            secret = Data(code.utf8)
        }
        let nonce = MusicRemoteHandshake.randomNonce()
        guard let exchange = try? MusicRemoteHandshake.exchange(mode: hello.mode, secret: secret, controllerID: hello.deviceID, hostID: deviceID(),
                                                                controllerNonce: hello.nonce, hostNonce: nonce),
              let data = try? JSONEncoder().encode(MusicRemoteHello(mode: hello.mode, deviceID: deviceID(), name: deviceName, publicKey: exchange.share, nonce: nonce))
        else { s.transport.close(.authenticationFailed); return }
        s.exchange = exchange
        s.controllerNonce = hello.nonce
        s.phase = .share
        s.transport.send(data)
    }

    /// The controller's half of the exchange. From here both sides hold the same keys only if they used the same code or paired key.
    private func handleShare(_ frame: Data, _ s: HostSession) {
        guard let exchange = s.exchange, let share = try? MusicRemoteShare.decode(frame),
              let keys = try? MusicRemoteHandshake.keys(exchange, peerShare: share.publicKey, mode: s.mode, controller: false, ownName: deviceName, peerName: s.peerName) else {
            s.transport.close(.authenticationFailed); return
        }
        s.exchange = nil
        s.sealer = MusicRemoteSealer(key: keys.hostToController)
        s.opener = MusicRemoteSealer(key: keys.controllerToHost)
        s.pairKey = keys.pairKey.withUnsafeBytes { Data($0) }
        s.phase = .auth
    }

    private func handleAuth(_ frame: Data, _ s: HostSession) {
        let now = clock()
        // Several handshakes can finish together, so the seats are counted when one does: a controller that proved itself but finds them full is not
        // stored as paired and does not use up the code.
        var seatsFull = false
        do {
            guard let plain = try s.opener?.open(frame), try MusicRemoteMessage.decode(plain).kind == .auth else { throw MusicRemoteError.authenticationFailed }
            let taken = sessions.values.filter({ $0.phase == .active }).count
            if s.mode == .pair {
                pairing.refresh(now: now)
                guard let used = s.codeUsed, pairing.activeCode(now: now) == used, let key = s.pairKey else { throw MusicRemoteError.authenticationFailed }
                if taken >= Self.maxSessions { seatsFull = true; throw MusicRemoteError.authenticationFailed }
                paired.add(deviceID: s.peerID, name: s.peerName, role: .controller, key: key, now: now)
                pairing.recordSuccess()
                codeTimer?.cancel(); codeTimer = nil
                publishPairing()
            } else {
                guard paired.record(s.peerID, role: .controller) != nil else { throw MusicRemoteError.notPaired }
                if taken >= Self.maxSessions { seatsFull = true; throw MusicRemoteError.authenticationFailed }
            }
        } catch {
            if seatsFull { s.transport.close(.rateLimited); return }
            if s.mode == .pair { pairing.recordFailure(now: now); publishPairing() }
            s.transport.close(.authenticationFailed)
            return
        }
        s.pairKey = nil
        s.phase = .active
        releaseSlot(s)
        s.timeout?.cancel()
        publishConnected()
        let state = player?.remoteSnapshot() ?? .idle
        s.lastSent = state
        send(.ready(state), to: s)
        startTicker()
    }

    private func handleActive(_ frame: Data, _ s: HostSession) {
        let message: MusicRemoteMessage
        do {
            guard let plain = try s.opener?.open(frame) else { throw MusicRemoteError.authenticationFailed }
            message = try MusicRemoteMessage.decode(plain)
        } catch { s.transport.close(.authenticationFailed); return }
        guard paired.record(s.peerID, role: .controller) != nil else { s.transport.close(.notPaired); return }
        switch message.kind {
        case .command:
            guard s.limiter.allow(at: ProcessInfo.processInfo.systemUptime) else {
                s.violations += 1
                if s.violations > 100 { s.transport.close(.rateLimited) }
                return
            }
            guard let command = message.command, let player else { return }
            player.apply(command)
            pushState(to: s, force: true)
        case .bye: s.transport.close(nil)
        default: break
        }
    }

    // MARK: state

    private func send(_ m: MusicRemoteMessage, to s: HostSession) {
        guard let data = try? m.encoded(), let sealed = try? s.sealer?.seal(data) else { s.transport.close(.malformed("send")); return }
        s.transport.send(sealed)
    }

    private func pushState(to s: HostSession, force: Bool) {
        guard s.phase == .active, let state = player?.remoteSnapshot() else { return }
        if !force && state == s.lastSent { return }
        s.lastSent = state
        send(.state(state), to: s)
    }

    /// One tick a second, and only while somebody is connected, so an idle host costs nothing.
    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                let active = self.sessions.values.filter { $0.phase == .active }
                if active.isEmpty { self.ticker = nil; return }
                for s in active {
                    // A session does not last forever: after a day the controller reconnects with its paired key.
                    if self.clock().timeIntervalSince(s.startedAt) > MusicRemoteLimits.maxSessionAge { s.transport.close(.timedOut); continue }
                    self.pushState(to: s, force: false)
                }
            }
        }
    }
}
