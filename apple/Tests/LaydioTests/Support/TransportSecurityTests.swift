import Foundation
import Testing
@testable import Laydio

@Suite("Transport security: HTTPS by default, plain HTTP only for media and local servers")
struct TransportSecurityTests {
    @Test func publicPlainAddressesAreAskedForOverHTTPS() {
        #expect(TransportSecurity.secured(URL(string: "http://feeds.example.com/show.xml?x=1")!).absoluteString == "https://feeds.example.com/show.xml?x=1")
        #expect(TransportSecurity.secured(URL(string: "http://img.example.org:80/a.png")!).absoluteString == "https://img.example.org/a.png")
        #expect(TransportSecurity.secured(URL(string: "HTTP://Example.COM/")!).scheme == "https")
    }

    @Test func localServersKeepPlainHTTP() {
        for s in ["http://192.168.1.20:4533/rest", "http://127.0.0.1:8080/", "http://localhost:4040/", "http://nas.local/stream", "http://nas:4533/", "http://[fe80::1]:4533/"] {
            #expect(TransportSecurity.secured(URL(string: s)!).absoluteString == s, "\(s)")
        }
    }

    @Test func secureAndNonWebAddressesAreUnchanged() {
        for s in ["https://example.com/a", "file:///tmp/a.mp3"] {
            #expect(TransportSecurity.secured(URL(string: s)!).absoluteString == s)
        }
        // a non-default port is kept (the server chose it), only the scheme changes
        #expect(TransportSecurity.secured(URL(string: "http://example.com:8000/live")!).absoluteString == "https://example.com:8000/live")
    }

    @Test func aRedirectToPlainHTTPIsFollowedOverHTTPS() {
        let original = URLRequest(url: URL(string: "https://feeds.example.com/a")!)
        let redirected = URLRequest(url: URL(string: "http://cdn.example.net/a.mp3")!)
        #expect(RedirectPolicy.sanitized(redirected, after: original).url?.scheme == "https")
    }

    @Test func aRedirectFromHTTPSToPlainHTTPIsNeverFollowedEvenForALocalServer() {
        let original = URLRequest(url: URL(string: "https://music.example.com/rest/stream")!)
        #expect(RedirectPolicy.next(URLRequest(url: URL(string: "http://192.168.1.20:4533/a")!), after: original) == nil)
        #expect(RedirectPolicy.next(URLRequest(url: URL(string: "http://nas.local/a")!), after: original) == nil)
        #expect(RedirectPolicy.next(URLRequest(url: URL(string: "http://cdn.example.net/a")!), after: original)?.url?.scheme == "https", "a public address is asked for over https instead")
    }

    @Test func aPlainServerMayRedirectWithinPlainHTTPOnTheLocalNetworkAndDropsItsLogin() throws {
        var original = URLRequest(url: URL(string: "http://192.168.1.20:4533/rest/stream?id=1")!)
        original.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        var next = URLRequest(url: URL(string: "http://192.168.1.21:4533/rest/stream?id=1")!)
        next.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        let followed = try #require(RedirectPolicy.next(next, after: original))
        #expect(followed.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func bothAppsKeepTransportSecurityOn() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Configuration/Info.plist", "../ios/Laydio/Info.plist"] {
            let data = try Data(contentsOf: root.appendingPathComponent(path))
            let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            let ats = try #require(plist["NSAppTransportSecurity"] as? [String: Any], "\(path)")
            #expect(ats["NSAllowsArbitraryLoads"] == nil, "\(path)")
            #expect(ats["NSAllowsArbitraryLoadsForMedia"] as? Bool == true, "\(path)")
            #expect(ats["NSAllowsLocalNetworking"] as? Bool == true, "\(path)")
            let domains = ats["NSExceptionDomains"] as? [String: [String: Any]] ?? [:]
            #expect(domains.values.allSatisfy { ($0["NSExceptionAllowsInsecureHTTPLoads"] as? Bool) != true }, "\(path)")
        }
    }
}
