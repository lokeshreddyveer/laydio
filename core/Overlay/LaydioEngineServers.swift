import Foundation

/// The listener's own Subsonic or Navidrome servers, under the iPhone's rules (`SubsonicServers`). The password is only held in memory here:
/// the app keeps it in its own secure store and hands it back with `server.password` each time it starts.
extension LaydioEngine {
    struct ServerRow: Encodable, Sendable { var id: String, label: String, address: String }
    struct ServerAnswer: Encodable, Sendable {
        var servers: [ServerRow]
        var added: String? = nil
        var problem: String? = nil
    }

    func serverCall(_ method: String, _ a: Arguments) async throws -> any Encodable & Sendable {
        func answer(added: String? = nil, problem: String? = nil) -> ServerAnswer {
            ServerAnswer(servers: SubsonicServers.load().map { ServerRow(id: $0.id, label: $0.label, address: $0.address) }, added: added, problem: problem)
        }
        switch method {
        case "server.add":
            let password = a.password ?? ""
            switch SubsonicServers.add(address: a.query ?? "", username: a.name ?? "", password: password, ownNetwork: a.flag == true) {
            case .failure(let p): return answer(problem: p.message)
            case .success(let server):
                // Kept only if it answers: one check, as the iPhone's Test button makes.
                guard let session = SubsonicServers.sessions([server], password: { _ in password }).first else {
                    SubsonicServers.remove(id: server.id)
                    return answer(problem: SubsonicStatus.notReachable.line)
                }
                let status = await SubsonicProbe.run(session, http: MusicHTTP())
                guard status.isWorking else {
                    SubsonicServers.remove(id: server.id)
                    return answer(problem: status.line)
                }
                registry.setEnabled(true, id: SubsonicProvider.providerID)
                return answer(added: server.id)
            }
        case "server.remove":
            SubsonicServers.remove(id: try need(a.id))
            if SubsonicServers.load().isEmpty { registry.setEnabled(false, id: SubsonicProvider.providerID) }
        case "server.cover":
            // A stored cover address holds no login; it is signed here, for the one request the picture loader is about to make.
            let signed = a.query.flatMap(URL.init(string:)).flatMap { SubsonicServers.signedCover($0) }
            return PictureAnswer(url: signed?.absoluteString)
        case "server.password":
            _ = MusicKeychain.shared.write(SubsonicServers.passwordAccount(try need(a.id)), try need(a.password))
        default: break
        }
        return answer()
    }
}
