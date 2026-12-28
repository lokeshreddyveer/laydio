import Foundation

// The C interface used by the Windows app (P/Invoke) and, through a small JNI file, by Android.
// Answers are UTF-8 JSON (a failure is {"error", "kind"}), valid only while the callback runs. Callbacks arrive during `laydio_pump`, on the thread that calls it.

public typealias LaydioCallback = @convention(c) (_ context: UnsafeMutableRawPointer?, _ ok: Int32, _ json: UnsafePointer<CChar>) -> Void

private struct Reply: @unchecked Sendable {
    let callback: LaydioCallback
    let context: UnsafeMutableRawPointer?
    func send(_ ok: Bool, _ text: String) { text.withCString { callback(context, ok ? 1 : 0, $0) } }
    func send(_ value: some Encodable) {
        guard let data = try? MusicJSONCoding.makeEncoder().encode(value) else { return send(false, "{\"error\":\"The answer could not be prepared.\",\"kind\":\"other\"}") }
        send(true, String(decoding: data, as: UTF8.self))
    }
}

/// `dataDirectory` is the app's private folder. `certificates` is a PEM bundle for HTTPS (needed on Android), or null.
/// Call once, on the app's main thread, before anything else.
@_cdecl("laydio_start")
public func laydio_start(_ dataDirectory: UnsafePointer<CChar>, _ certificates: UnsafePointer<CChar>?) {
    let home = String(cString: dataDirectory)
#if os(Android) || os(Linux)
    setenv("HOME", home, 1)
    setenv("CFFIXED_USER_HOME", home, 1)
    if let certificates { setenv("URLSessionCertificateAuthorityInfoFile", certificates, 1) }
#endif
    MainActor.assumeIsolated {
        let directory = URL(fileURLWithPath: home, isDirectory: true)
        LaydioPreferencesFile.load(from: directory)
        LaydioEngine.shared.start(directory: directory)
    }
}

/// Runs waiting main-thread work. The host calls this on its main thread while requests are outstanding.
@_cdecl("laydio_pump")
public func laydio_pump() {
    _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001))
}

@_cdecl("laydio_sources")
public func laydio_sources(_ context: UnsafeMutableRawPointer?, _ callback: LaydioCallback) {
    let reply = Reply(callback: callback, context: context)
    Task { @MainActor in reply.send(LaydioEngine.shared.sources()) }
}

@_cdecl("laydio_set_source")
public func laydio_set_source(_ id: UnsafePointer<CChar>, _ enabled: Int32) {
    let id = String(cString: id)
    Task { @MainActor in LaydioEngine.shared.setSource(id, enabled: enabled != 0); LaydioPreferencesFile.save() }
}

@_cdecl("laydio_search")
public func laydio_search(_ query: UnsafePointer<CChar>, _ context: UnsafeMutableRawPointer?, _ callback: LaydioCallback) {
    let query = String(cString: query), reply = Reply(callback: callback, context: context)
    Task { @MainActor in reply.send(await LaydioEngine.shared.search(query)) }
}

/// `trackJSON` is one entry of the search answer, unchanged.
@_cdecl("laydio_stream")
public func laydio_stream(_ trackJSON: UnsafePointer<CChar>, _ context: UnsafeMutableRawPointer?, _ callback: LaydioCallback) {
    let data = Data(String(cString: trackJSON).utf8), reply = Reply(callback: callback, context: context)
    Task { @MainActor in
        do {
            let track = try MusicJSONCoding.makeDecoder().decode(MusicTrack.self, from: data)
            reply.send(try await LaydioEngine.shared.stream(for: track))
        } catch {
            reply.send(false, MusicErrorEnvelope.json(for: error))
        }
    }
}

/// Library, home, albums, artists, lyrics and "keep playing": see `LaydioEngine.call`.
@_cdecl("laydio_call")
public func laydio_call(_ method: UnsafePointer<CChar>, _ arguments: UnsafePointer<CChar>, _ context: UnsafeMutableRawPointer?, _ callback: LaydioCallback) {
    let method = String(cString: method), data = Data(String(cString: arguments).utf8), reply = Reply(callback: callback, context: context)
    Task { @MainActor in
        do {
            let a = try MusicJSONCoding.makeDecoder().decode(LaydioEngine.Arguments.self, from: data)
            let answer = try await LaydioEngine.shared.call(method, a)
            LaydioPreferencesFile.save(after: method)
            reply.send(answer)
        } catch {
            reply.send(false, MusicErrorEnvelope.json(for: error))
        }
    }
}
