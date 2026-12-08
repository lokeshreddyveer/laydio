// Security-scoped access is an Apple sandbox idea; elsewhere a chosen file is simply readable.
#if !canImport(Darwin)
import Foundation

extension URL {
    func startAccessingSecurityScopedResource() -> Bool { true }
    func stopAccessingSecurityScopedResource() {}
}
#endif
