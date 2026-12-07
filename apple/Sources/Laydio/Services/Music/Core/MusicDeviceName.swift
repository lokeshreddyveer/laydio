import Foundation
#if canImport(SystemConfiguration) && os(macOS)
import SystemConfiguration
#endif
#if canImport(UIKit)
import UIKit
#endif

/// This device's own name ("Lokesh's MacBook Pro"), read without the network. `ProcessInfo.hostName` resolves the host through DNS and can block
/// the thread for many seconds on some networks; it is never used for a display name.
enum MusicDeviceName {
    static func current() -> String {
        #if canImport(SystemConfiguration) && os(macOS)
        if let n = SCDynamicStoreCopyComputerName(nil, nil) as String?, !n.isEmpty { return n }
        if let n = SCDynamicStoreCopyLocalHostName(nil) as String?, !n.isEmpty { return n }
        return ""
        #elseif canImport(UIKit)
        return MainActor.assumeIsolated { UIDevice.current.name }
        #else
        return ""
        #endif
    }
}
