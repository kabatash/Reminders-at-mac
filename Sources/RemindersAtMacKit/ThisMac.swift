import CryptoKit
import Foundation
import IOKit
import SystemConfiguration

/// Facts about the Mac we're running on.
public enum ThisMac {
    /// The computer name, e.g. "Anna's MacBook Pro" (System Settings › General › About › Name).
    public static var computerName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName ?? "Mac"
    }

    /// The Bonjour name, e.g. "Annas-MacBook-Pro".
    public static var localHostName: String {
        (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? ""
    }

    /// Marketing name, e.g. "Mac mini (2024)", falling back to the model identifier ("Mac16,11").
    public static var model: String { productName() ?? hardwareModel }

    /// An SF Symbol for a Mac with this model name.
    public static func symbol(forModel model: String) -> String {
        let m = model.lowercased()
        if m.contains("macbook") { return "laptopcomputer" }
        if m.contains("mini") { return "macmini" }
        if m.contains("studio") { return "macstudio" }
        if m.contains("mac pro") { return "macpro.gen3" }
        return "desktopcomputer"
    }

    /// Hardware model identifier, e.g. "Mac16,11".
    public static var hardwareModel: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "Mac" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    /// A stable, anonymous ID for this Mac: the hardware UUID, salted and hashed (the raw UUID never
    /// leaves the Mac). Falls back to a random ID kept in UserDefaults.
    ///
    /// The salt is fixed on purpose: changing it would give every Mac a new ID (and a duplicate registry entry).
    public static func id(defaults: UserDefaults = .standard) -> String {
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

    private static func productName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data else { return nil }
        let name = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
}
