import CryptoKit
import Foundation
import IOKit
import SystemConfiguration

/// Facts about the Mac we're running on.
enum ThisMac {
    /// "Rob's MacBook Pro" (System Settings › General › About › Name).
    static var computerName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName ?? "Mac"
    }

    /// Bonjour name, e.g. "Robs-MacBook-Pro".
    static var localHostName: String {
        (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? ""
    }

    /// Hardware model identifier, e.g. "Mac16,11".
    static var model: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "Mac" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    /// Stable ID for this Mac: the hardware UUID, hashed (so the raw UUID never leaves the Mac).
    /// Falls back to a UUID generated once and kept in UserDefaults.
    static func id(defaults: UserDefaults = .standard) -> String {
        if let uuid = platformUUID() {
            let digest = SHA256.hash(data: Data("com.kabatash.RemindersAtMac:\(uuid)".utf8))
            return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        }
        if let saved = defaults.string(forKey: "macID.fallback") { return saved }
        let generated = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
        defaults.set(generated, forKey: "macID.fallback")
        return generated
    }

    private static func platformUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
    }
}
