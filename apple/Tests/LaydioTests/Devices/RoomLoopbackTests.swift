import Foundation
import Network
import Testing
@testable import Laydio

@MainActor private final class FakeRoomPlayer: MusicRoomPlayable {
    var roomTrack: MusicTrack?
    var roomCurrentKey: String?
    var roomLivePosition: TimeInterval = 0
    var roomIsPlaying = false
    var roomIsBuffering = false
    var roomHasFailed = false
    var roomQueueWindow: [MusicTrack] = []
    var roomTick: Double = 0
    func roomLoad(_ track: MusicTrack, at position: TimeInterval, autoplay: Bool) {}
    func roomSeek(to position: TimeInterval) {}
    func roomSetRate(_ rate: Float) {}
    func roomPause() {}
    func roomResume() {}
    func roomStop() {}
    func roomEnqueue(_ track: MusicTrack) {}
}

@MainActor private final class RoomRig {
    let player = FakeRoomPlayer()
    let host: MusicRoomHost
    var port: UInt16 = 0
    let hostID = "room-host-id"

    init() {
        host = MusicRoomHost(deviceID: { "room-host-id" }, deviceName: "Living room", source: player)
        host.loopbackOnly = true
    }

    func open() async -> Bool {
        host.open()
        let up = await eventually { self.host.listeningPort != nil && self.host.code != nil }
        guard up, let p = host.listeningPort else { return false }
        port = p
        return true
    }

    func guest(_ identity: MusicRoomIdentity, id: String? = nil, proofFrom other: MusicRoomIdentity? = nil, expecting: String? = nil) -> MusicRoomGuest {
        let signer = other ?? identity
        let g = MusicRoomGuest(deviceID: id ?? identity.deviceID, name: "Guest",
                               proof: { binding, hostID in signer.joinProof(binding: binding, hostID: hostID) })
        g.expectedHostID = expecting
        return g
    }

    func close() { host.close() }
}

@MainActor private func newIdentity() -> MusicRoomIdentity { MusicRoomIdentity(store: MusicRemoteMemoryStore()) }

@MainActor @Suite(.serialized) struct RoomLoopbackTests {
    @Test func aGuestWithTheRightCodeIsAskedAboutAndJoinsOnApproval() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let id = newIdentity()
        let g = r.guest(id, expecting: r.hostID)
        var closedWith: MusicRoomError??
        g.onClosed = { closedWith = .some($0) }
        g.connect(to: loopbackEndpoint(r.port), code: r.host.code ?? "")
        #expect(await eventually { !r.host.pendingJoins.isEmpty })
        #expect(r.host.pendingJoins.first?.id == id.deviceID, "the id the host shows is the one made from the guest's key")
        r.host.approveJoin(id.deviceID)
        #expect(await eventually { g.phase == .member })
        #expect(closedWith == nil)
        #expect(r.host.participants.contains { $0.id == id.deviceID })
        g.leave()
    }

    @Test func aWrongCodeNeverReachesTheApprovalList() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let right = r.host.code ?? ""
        let wrong = right == "123456" ? "654321" : "123456"
        let g = r.guest(newIdentity())
        g.connect(to: loopbackEndpoint(r.port), code: wrong)
        #expect(await eventually { g.phase == .closed })
        #expect(r.host.pendingJoins.isEmpty && r.host.participants.map(\.id) == [r.hostID], "only the host is in the room")
    }

    @Test func aHostWithAnotherIdThanTheRoomThatWasPickedIsRefusedBeforeAnyJoin() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let g = r.guest(newIdentity(), expecting: "some-other-room")
        g.connect(to: loopbackEndpoint(r.port), code: r.host.code ?? "")
        #expect(await eventually { g.phase == .closed })
        #expect(r.host.pendingJoins.isEmpty, "the join was never sent")
    }

    @Test func aGuestClaimingAnotherDevicesIdIsRefused() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let victim = newIdentity(), attacker = newIdentity()
        // Right code, a valid signature, but over the victim's id with the attacker's key.
        let g = r.guest(attacker, id: victim.deviceID)
        g.connect(to: loopbackEndpoint(r.port), code: r.host.code ?? "")
        #expect(await eventually { g.phase == .closed })
        #expect(r.host.pendingJoins.isEmpty && r.host.participants.map(\.id) == [r.hostID], "only the host is in the room")
    }

    @Test func aGuestOnTheFirstProtocolIsToldToUpdate() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let raw = RawPeer(port: r.port)
        #expect(await eventually { raw.ready })
        raw.send(#"{"v":1,"deviceID":"old","name":"Old","publicKey":"","nonce":""}"#)
        #expect(await eventually { raw.closed })
        let body = raw.frames.first.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        #expect((body?["error"] as? String)?.contains("Update") == true)
        #expect(r.host.pendingJoins.isEmpty)
    }

    @Test func aShareBeforeAHelloEndsTheConnection() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let raw = RawPeer(port: r.port)
        #expect(await eventually { raw.ready })
        raw.send(try! JSONEncoder().encode(MusicRoomShare(publicKey: Data(repeating: 7, count: 32))))
        #expect(await eventually { raw.closed })
    }

    @Test func oneAddressCannotHoldMoreThanTwoHandshakesOpen() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let a = RawPeer(port: r.port), b = RawPeer(port: r.port), c = RawPeer(port: r.port)
        #expect(await eventually { c.closed })
        #expect(!a.closed && !b.closed)
        a.close(); b.close()
    }

    @Test func fiveWrongCodesLockTheRoom() async {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let right = r.host.code ?? ""
        let wrong = right == "123456" ? "654321" : "123456"
        for _ in 0..<5 {
            let g = r.guest(newIdentity())
            g.connect(to: loopbackEndpoint(r.port), code: wrong)
            #expect(await eventually { g.phase == .closed })
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        #expect(await eventually { r.host.lockedUntil != nil })
        #expect(r.host.code == nil)
    }

    @Test func aJoinForADifferentIdThanTheHelloAnnouncedIsRefused() async throws {
        let r = RoomRig(); defer { r.close() }
        #expect(await r.open())
        let victim = newIdentity(), attacker = newIdentity()
        let code = try #require(r.host.code)
        let raw = RawPeer(port: r.port)
        #expect(await eventually { raw.ready })
        // The hello names the victim; everything after is honest about the attacker's own key.
        let nonce = MusicRemoteHandshake.randomNonce()
        raw.send(try JSONEncoder().encode(MusicRoomHello(deviceID: victim.deviceID, name: "Guest", publicKey: Data(), nonce: nonce)))
        #expect(await eventually { !raw.frames.isEmpty })
        let hostHello = try MusicRoomHello.decode(try #require(raw.frames.first))
        let exchange = try MusicRoomHandshake.exchange(code: code, guestID: victim.deviceID, hostID: hostHello.deviceID, guestNonce: nonce, hostNonce: hostHello.nonce)
        let keys = try MusicRoomHandshake.keys(exchange, peerShare: hostHello.publicKey, guest: true)
        raw.send(try JSONEncoder().encode(MusicRoomShare(publicKey: exchange.share)))
        let proof = try #require(attacker.joinProof(binding: keys.binding, hostID: hostHello.deviceID))
        var sealer = MusicRemoteSealer(key: keys.guestToHost)
        raw.send(try sealer.seal(try MusicRoomMessage.join(id: attacker.deviceID, name: "Guest", key: proof.key, sig: proof.sig).encoded()))
        #expect(await eventually { raw.closed })
        #expect(r.host.pendingJoins.isEmpty, "not queued under either id")
    }

    // Room version gate: what the advertisement says, and what joining does with it.

    private func service(_ name: String) -> NWEndpoint { .service(name: name, type: "_laydio-room._tcp", domain: "local", interface: nil) }

    @Test func aRoomAdvertisementCarriesItsVersionAndIdentity() throws {
        let room = try #require(MusicRoomDiscovery.room(name: "Living room", txt: ["room": "1", "id": "host-1", "v": "2"], endpoint: service("Living room")))
        #expect(room.id == "host-1" && room.version == 2 && room.speaks(2))
        let old = try #require(MusicRoomDiscovery.room(name: "Old", txt: ["room": "1", "v": "1"], endpoint: service("Old")))
        #expect(old.version == 1 && !old.speaks(MusicRoomLimits.version))
        let silent = try #require(MusicRoomDiscovery.room(name: "Silent", txt: ["room": "1"], endpoint: service("Silent")))
        #expect(silent.version == nil && silent.speaks(MusicRoomLimits.version), "no version advertised: the host's own handshake decides")
        let junk = try #require(MusicRoomDiscovery.room(name: "Junk", txt: ["room": "1", "v": "two"], endpoint: service("Junk")))
        #expect(junk.version == nil)
        #expect(MusicRoomDiscovery.room(name: "Device", txt: ["id": "x", "v": "2"], endpoint: service("Device")) == nil, "a plain devices listener is not a room")
    }

    @Test func aDevicesAdvertisementAlsoCarriesItsVersionAndSkipsRooms() throws {
        let d = try #require(MusicDeviceDiscovery.peer(name: "Kitchen Mac", txt: ["id": "mac-1", "v": "2"], endpoint: service("Kitchen Mac")))
        #expect(d.id == "mac-1" && d.version == 2)
        #expect(MusicDeviceDiscovery.peer(name: "Room", txt: ["room": "1", "v": "2"], endpoint: service("Room")) == nil)
        let old = try #require(MusicDeviceDiscovery.peer(name: "Old", txt: ["v": "1"], endpoint: service("Old")))
        #expect(!old.speaks(MusicRemoteLimits.version))
    }

    @Test func joiningARoomOnAnotherVersionIsRefusedBeforeAnyConnection() throws {
        let session = MusicRoomSession(player: FakeRoomPlayer(), hasAudioSource: { true }, store: MusicRemoteMemoryStore())
        let old = MusicPeer(id: "old", name: "Old", endpoint: loopbackEndpoint(9), version: MusicRoomLimits.version - 1)
        session.join(old, code: "123456")
        #expect(session.role == .none, "no guest connection was made")
        #expect(session.errorMessage == MusicRoomError.unsupportedVersion.message)
        let same = MusicPeer(id: "new", name: "New", endpoint: loopbackEndpoint(9), version: MusicRoomLimits.version)
        session.join(same, code: "123456")
        #expect(session.role == .guest && session.errorMessage == nil)
        session.leave()
    }
}
