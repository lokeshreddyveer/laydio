import Foundation
import Network
import Testing
@testable import Laydio

@MainActor private final class Rig {
    let hostPaired = MusicPairedDevices(store: MusicRemoteMemoryStore())
    let clientPaired = MusicPairedDevices(store: MusicRemoteMemoryStore())
    let clock = LoopbackClock()
    let player = FakeRemotePlayer()
    let host: MusicRemoteHost
    let client: MusicRemoteClient
    var port: UInt16 = 0

    init() {
        let c = clock
        host = MusicRemoteHost(deviceID: { "host-id" }, deviceName: "Kitchen Mac", paired: hostPaired, player: player, clock: { c.now })
        host.loopbackOnly = true
        client = MusicRemoteClient(deviceID: { "phone-id" }, deviceName: "Phone", paired: clientPaired)
    }

    func start() async -> Bool {
        host.start()
        let up = await eventually { self.host.listeningPort != nil }
        guard up, let p = host.listeningPort else { return false }
        port = p
        return true
    }

    var peer: MusicPeer { MusicPeer(id: "host-id", name: "Kitchen Mac", endpoint: loopbackEndpoint(port), version: MusicRemoteLimits.version) }

    func pair(code: String? = nil) async -> Bool {
        host.openPairing()
        let shown = code ?? host.pairingCode ?? ""
        client.connect(to: peer, code: shown)
        return await eventually { self.client.status == .connected }
    }

    func stop() { client.disconnect(); host.stop() }
}

@MainActor @Suite(.serialized) struct RemoteLoopbackTests {
    @Test func aDeviceShowingTheRightCodePairsAndBothSidesKeepTheKey() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        #expect(await r.pair())
        #expect(await eventually { r.host.connectedNames == ["Phone"] })
        #expect(r.hostPaired.record("phone-id", role: .controller) != nil)
        #expect(r.clientPaired.record("host-id", role: .host) != nil)
        #expect(r.hostPaired.record("phone-id", role: .controller)?.key == r.clientPaired.record("host-id", role: .host)?.key)
    }

    @Test func aWrongCodeIsRefusedAndNothingIsStored() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        r.host.openPairing()
        let right = r.host.pairingCode ?? ""
        let wrong = right == "123456" ? "654321" : "123456"
        r.client.connect(to: r.peer, code: wrong)
        #expect(await eventually { if case .failed = r.client.status { return true } else { return false } })
        #expect(r.host.connectedNames.isEmpty)
        #expect(r.hostPaired.devices.isEmpty && r.clientPaired.devices.isEmpty)
    }

    @Test func fiveWrongCodesLockPairingAndTheRightOneIsThenRefused() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        r.host.openPairing()
        let right = r.host.pairingCode ?? ""
        let wrong = right == "123456" ? "654321" : "123456"
        for _ in 0..<5 {
            let c = MusicRemoteClient(deviceID: { "phone-id" }, deviceName: "Phone", paired: MusicPairedDevices(store: MusicRemoteMemoryStore()))
            c.connect(to: r.peer, code: wrong)
            #expect(await eventually { if case .failed = c.status { return true } else { return false } })
        }
        #expect(await eventually { r.host.pairingLockedUntil != nil })
        #expect(r.host.pairingCode == nil)
        r.client.connect(to: r.peer, code: right)
        #expect(await eventually { if case .failed = r.client.status { return true } else { return false } })
        #expect(r.hostPaired.devices.isEmpty)
    }

    @Test func aPairedControllerReconnectsWithItsKeyAndARevokedOneCannot() async throws {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        #expect(await r.pair())
        r.client.disconnect()
        #expect(await eventually { r.host.connectedNames.isEmpty })
        r.client.connect(to: r.peer, code: nil)
        #expect(await eventually { r.client.status == .connected })
        r.client.disconnect()
        let record = try #require(r.hostPaired.record("phone-id", role: .controller))
        r.hostPaired.revoke(record)
        r.client.connect(to: r.peer, code: nil)
        #expect(await eventually { if case .failed = r.client.status { return true } else { return false } })
    }

    @Test func aSessionEndsAfterADay() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        #expect(await r.pair())
        r.clock.now.addTimeInterval(MusicRemoteLimits.maxSessionAge + 5)
        #expect(await eventually(6) { r.host.connectedNames.isEmpty })
    }

    @Test func aDeviceOnTheFirstProtocolIsToldToUpdateAndHungUpOn() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        let raw = RawPeer(port: r.port)
        #expect(await eventually { raw.ready })
        raw.send(#"{"v":1,"mode":"pair","deviceID":"old","name":"Old","publicKey":"","nonce":""}"#)
        #expect(await eventually { raw.closed })
        let body = raw.frames.first.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        #expect((body?["error"] as? String)?.contains("Update") == true, "the old app can show this as it is")
        #expect(body?["v"] as? Int == 1, "in the shape the old app reads")
        #expect(r.host.connectedNames.isEmpty)
    }

    @Test func aMessageOutOfOrderEndsTheConnection() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        // A key share before any hello.
        let early = RawPeer(port: r.port)
        #expect(await eventually { early.ready })
        early.send(try! JSONEncoder().encode(MusicRemoteShare(publicKey: Data(repeating: 9, count: 32))))
        #expect(await eventually { early.closed })
        // A second hello where the share belongs.
        r.host.openPairing()
        let twice = RawPeer(port: r.port)
        #expect(await eventually { twice.ready })
        let hello = MusicRemoteHello(mode: .pair, deviceID: "x", name: "X", publicKey: Data(), nonce: MusicRemoteHandshake.randomNonce())
        twice.send(try! JSONEncoder().encode(hello))
        #expect(await eventually { !twice.frames.isEmpty })
        twice.send(try! JSONEncoder().encode(hello))
        #expect(await eventually { twice.closed })
    }

    @Test func aGarbageFrameEndsTheConnectionWithoutAnAnswer() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        let raw = RawPeer(port: r.port)
        #expect(await eventually { raw.ready })
        raw.send("not json at all")
        #expect(await eventually { raw.closed })
        #expect(raw.frames.isEmpty)
    }

    @Test func oneAddressCannotHoldMoreThanTwoHandshakesOpen() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        let a = RawPeer(port: r.port), b = RawPeer(port: r.port), c = RawPeer(port: r.port)
        #expect(await eventually { c.closed }, "the third open handshake from this address is dropped")
        #expect(!a.closed && !b.closed)
        a.close()
        #expect(await eventually { a.closed })
        try? await Task.sleep(nanoseconds: 400_000_000)   // the host sees the hang-up a moment later
        let d = RawPeer(port: r.port)
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(!d.closed, "a freed slot can be used again")
        b.close(); d.close()
    }

    @Test func aHandshakeThatNeverFinishesIsDroppedAndFreesItsSlot() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        let raw = RawPeer(port: r.port)
        #expect(await eventually { raw.ready })
        #expect(await eventually(14) { raw.closed })
    }

    @Test func aControllerAfterAnIdleFloodStillConnects() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        let idle = [RawPeer(port: r.port), RawPeer(port: r.port), RawPeer(port: r.port), RawPeer(port: r.port)]
        try? await Task.sleep(nanoseconds: 300_000_000)
        r.host.openPairing()
        // Two idle handshakes fit; the gate drops the rest, so a real controller from the same address gets a slot once one frees.
        idle[0].close(); idle[1].close()
        #expect(await eventually { idle[0].closed && idle[1].closed })
        try? await Task.sleep(nanoseconds: 400_000_000)
        r.client.connect(to: r.peer, code: r.host.pairingCode)
        #expect(await eventually { r.client.status == .connected })
        idle.forEach { $0.close() }
    }

    @Test func aTimedOutConnectionDoesNotFailTheOneThatReplacedIt() async throws {
        let a = try SilentListener(), b = try SilentListener()
        defer { a.stop(); b.stop() }
        let aUp = await a.waitUntilListening(), bUp = await b.waitUntilListening()
        #expect(aUp && bUp)
        let client = MusicRemoteClient(deviceID: { "phone-id" }, deviceName: "Phone", paired: MusicPairedDevices(store: MusicRemoteMemoryStore()))
        client.connectTimeout = 0.6
        func peer(_ port: UInt16) -> MusicPeer { MusicPeer(id: "x\(port)", name: "Silent", endpoint: loopbackEndpoint(port), version: MusicRemoteLimits.version) }
        client.connect(to: peer(a.port), code: "123456")
        try? await Task.sleep(nanoseconds: 400_000_000)
        client.connect(to: peer(b.port), code: "123456")        // the person chose another device
        try? await Task.sleep(nanoseconds: 400_000_000)         // the first attempt's timer would have fired by now
        #expect(client.status == .connecting, "the second attempt is still within its own time")
        #expect(await eventually(3) { if case .failed = client.status { return true } else { return false } }, "and it does time out in the end")
        client.disconnect()
    }

    @Test func aFifthControllerIsRefusedWhenFourSessionsAreOpen() async {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        var clients: [MusicRemoteClient] = []
        for i in 0..<4 {
            let c = MusicRemoteClient(deviceID: { "phone-\(i)" }, deviceName: "Phone \(i)", paired: MusicPairedDevices(store: MusicRemoteMemoryStore()))
            r.host.openPairing()
            c.connect(to: r.peer, code: r.host.pairingCode)
            #expect(await eventually { c.status == .connected })
            clients.append(c)
        }
        let fifth = MusicRemoteClient(deviceID: { "phone-5" }, deviceName: "Phone 5", paired: MusicPairedDevices(store: MusicRemoteMemoryStore()))
        r.host.openPairing()
        fifth.connect(to: r.peer, code: r.host.pairingCode)
        #expect(await eventually { if case .failed = fifth.status { return true } else { return false } })
        #expect(r.host.connectedNames.count == 4)
        #expect(r.hostPaired.record("phone-5", role: .controller) == nil, "a refused controller is not stored as paired")
        clients.forEach { $0.disconnect() }
    }

    @Test func twoHandshakesFinishingTogetherCannotTakeMoreThanTheLastSeat() async throws {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        func client(_ n: Int) -> MusicRemoteClient {
            MusicRemoteClient(deviceID: { "phone-\(n)" }, deviceName: "Phone \(n)", paired: MusicPairedDevices(store: MusicRemoteMemoryStore()))
        }
        // Two controllers are paired first and then leave; three others hold seats.
        var late: [MusicRemoteClient] = []
        for n in 4...5 {
            let c = client(n)
            r.host.openPairing()
            c.connect(to: r.peer, code: r.host.pairingCode)
            #expect(await eventually { c.status == .connected })
            c.disconnect()
            #expect(await eventually { !r.host.connectedNames.contains("Phone \(n)") })
            late.append(c)
        }
        var seated: [MusicRemoteClient] = []
        for n in 1...3 {
            let c = client(n)
            r.host.openPairing()
            c.connect(to: r.peer, code: r.host.pairingCode)
            #expect(await eventually { c.status == .connected })
            seated.append(c)
        }
        // Both reconnect while the host holds their last handshake message, then both are let through at once.
        r.host.holdAuthFrames = true
        for c in late { c.connect(to: r.peer, code: nil) }
        try await Task.sleep(nanoseconds: 700_000_000)
        r.host.releaseHeldAuth()
        #expect(await eventually {
            late.filter { $0.status == .connected }.count == 1 && late.filter { if case .failed = $0.status { return true } else { return false } }.count == 1
        }, "one takes the seat, the other is told the host is busy")
        #expect(r.host.connectedNames.count == 4)
        seated.forEach { $0.disconnect() }
        late.forEach { $0.disconnect() }
    }

    @Test func aControllerPairingWhenTheLastSeatIsTakenFirstIsNotStoredAndKeepsTheCode() async throws {
        let r = Rig(); defer { r.stop() }
        #expect(await r.start())
        func client(_ n: Int) -> MusicRemoteClient {
            MusicRemoteClient(deviceID: { "phone-\(n)" }, deviceName: "Phone \(n)", paired: MusicPairedDevices(store: MusicRemoteMemoryStore()))
        }
        let b = client(4)
        r.host.openPairing()
        b.connect(to: r.peer, code: r.host.pairingCode)
        #expect(await eventually { b.status == .connected })
        b.disconnect()
        #expect(await eventually { !r.host.connectedNames.contains("Phone 4") })
        var seated: [MusicRemoteClient] = []
        for n in 1...3 {
            let c = client(n)
            r.host.openPairing()
            c.connect(to: r.peer, code: r.host.pairingCode)
            #expect(await eventually { c.status == .connected })
            seated.append(c)
        }
        // A new device shows the right code, but its last message is held while an already paired one takes the fourth seat.
        let newcomer = client(9)
        r.host.openPairing()
        let code = r.host.pairingCode
        r.host.holdAuthFrames = true
        newcomer.connect(to: r.peer, code: code)
        try await Task.sleep(nanoseconds: 700_000_000)
        r.host.holdAuthFrames = false
        b.connect(to: r.peer, code: nil)
        #expect(await eventually { b.status == .connected })
        r.host.releaseHeldAuth()
        #expect(await eventually { if case .failed = newcomer.status { return true } else { return false } })
        #expect(r.hostPaired.record("phone-9", role: .controller) == nil, "refused, so not stored as paired")
        #expect(r.host.pairingCode == code, "the code was not used up")
        seated.forEach { $0.disconnect() }
        b.disconnect()
    }
}
