import Foundation

/// The bits of `NSUbiquitousKeyValueStore` we use, so tests can swap in memory storage.
@MainActor
protocol KeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data, forKey key: String)
    func removeObject(forKey key: String)
    var allKeys: [String] { get }
    @discardableResult func synchronize() -> Bool
}

/// iCloud key-value storage. Works offline / signed out too: values are kept locally
/// and synced when iCloud is available.
@MainActor
final class UbiquitousKeyValueStore: KeyValueStore {
    let store = NSUbiquitousKeyValueStore.default

    func data(forKey key: String) -> Data? { store.data(forKey: key) }
    func set(_ data: Data, forKey key: String) { store.set(data, forKey: key) }
    func removeObject(forKey key: String) { store.removeObject(forKey: key) }
    var allKeys: [String] { Array(store.dictionaryRepresentation.keys) }
    @discardableResult func synchronize() -> Bool { store.synchronize() }
}

@MainActor
final class MemoryKeyValueStore: KeyValueStore {
    var values: [String: Data] = [:]
    func data(forKey key: String) -> Data? { values[key] }
    func set(_ data: Data, forKey key: String) { values[key] = data }
    func removeObject(forKey key: String) { values[key] = nil }
    var allKeys: [String] { Array(values.keys) }
    @discardableResult func synchronize() -> Bool { true }
}
