import Foundation
import Security

/// The small key-value interface ``SettingsStore`` needs. Three implementations:
///
/// - ``UbiquitousKeyValueStore``: iCloud key-value storage, synced across the user's Macs.
/// - ``UserDefaultsKeyValueStore``: this Mac only, for builds without the iCloud entitlement.
/// - ``MemoryKeyValueStore``: for tests.
@MainActor
public protocol KeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data, forKey key: String)
    func removeObject(forKey key: String)
    var allKeys: [String] { get }
    /// True if values are shared with the user's other Macs.
    var isSynced: Bool { get }
    @discardableResult func synchronize() -> Bool
}

/// Picks iCloud storage when this build has the key-value entitlement, otherwise local storage.
@MainActor
public func makeDefaultKeyValueStore() -> KeyValueStore {
    UbiquitousKeyValueStore.isAvailable ? UbiquitousKeyValueStore() : UserDefaultsKeyValueStore()
}

/// iCloud key-value storage (`NSUbiquitousKeyValueStore`). Also works offline or signed out of iCloud:
/// values are kept locally and synced when iCloud is available. Requires the
/// `com.apple.developer.ubiquity-kvstore-identifier` entitlement (a paid developer team).
@MainActor
public final class UbiquitousKeyValueStore: KeyValueStore {
    public let store = NSUbiquitousKeyValueStore.default

    public init() {}

    /// Whether the running app is signed with the iCloud key-value entitlement.
    public nonisolated static var isAvailable: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.ubiquity-kvstore-identifier" as CFString, nil) != nil
    }

    public func data(forKey key: String) -> Data? { store.data(forKey: key) }
    public func set(_ data: Data, forKey key: String) { store.set(data, forKey: key) }
    public func removeObject(forKey key: String) { store.removeObject(forKey: key) }
    public var allKeys: [String] { Array(store.dictionaryRepresentation.keys) }
    public var isSynced: Bool { true }
    @discardableResult public func synchronize() -> Bool { store.synchronize() }
}

/// Local stand-in for iCloud storage (settings stay on this Mac).
@MainActor
public final class UserDefaultsKeyValueStore: KeyValueStore {
    private let defaults: UserDefaults
    private let prefix = "kvs."

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func data(forKey key: String) -> Data? { defaults.data(forKey: prefix + key) }
    public func set(_ data: Data, forKey key: String) { defaults.set(data, forKey: prefix + key) }
    public func removeObject(forKey key: String) { defaults.removeObject(forKey: prefix + key) }
    public var allKeys: [String] {
        defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }
    public var isSynced: Bool { false }
    @discardableResult public func synchronize() -> Bool { true }
}

/// In-memory store for tests.
@MainActor
public final class MemoryKeyValueStore: KeyValueStore {
    public var values: [String: Data] = [:]
    public init() {}
    public func data(forKey key: String) -> Data? { values[key] }
    public func set(_ data: Data, forKey key: String) { values[key] = data }
    public func removeObject(forKey key: String) { values[key] = nil }
    public var allKeys: [String] { Array(values.keys) }
    public var isSynced: Bool { true }
    @discardableResult public func synchronize() -> Bool { true }
}
