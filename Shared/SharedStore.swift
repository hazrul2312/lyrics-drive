import Foundation
import Security

enum SharedStore {
    static let widgetKind = "LyricsDriveWidget"
    // Unsigned cloud builds have no Apple team prefix. Discover the actual prefix
    // after local re-signing instead of baking an empty AppIdentifierPrefix into Info.plist.
    private static let group: String? = {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        let key = UUID().uuidString
        let probe: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "LyricsDrive.PrefixProbe", kSecAttrAccount as String: key,
            kSecValueData as String: Data([0]), kSecReturnAttributes as String: true,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var result: CFTypeRef?
        let status = SecItemAdd(probe as CFDictionary, &result)
        let deletion: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "LyricsDrive.PrefixProbe", kSecAttrAccount as String: key]
        if status == errSecSuccess { SecItemDelete(deletion as CFDictionary) }
        guard status == errSecSuccess, let attributes = result as? [String: Any],
              let defaultGroup = attributes[kSecAttrAccessGroup as String] as? String,
              let prefix = defaultGroup.split(separator: ".").first else {
            return Bundle.main.object(forInfoDictionaryKey: "SharedKeychainGroup") as? String
        }
        let mainBundle = bundleID.hasSuffix(".widget") ? String(bundleID.dropLast(7)) : bundleID
        return "\(prefix).\(mainBundle)"
    }()
    private static let service = "LyricsDrive"

    private static func query(_ key: String) -> [String: Any] {
        var result: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service, kSecAttrAccount as String: key]
        if let group, !group.isEmpty { result[kSecAttrAccessGroup as String] = group }
        return result
    }

    static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, key: String) throws {
        let data = try JSONEncoder().encode(value)
        let q = query(key)
        let attributes: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(q.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw StoreError.failed(status) }
    }

    static func remove(_ key: String) { SecItemDelete(query(key) as CFDictionary) }
    static var snapshot: LyricsSnapshot { load("snapshot", as: LyricsSnapshot.self) ?? .empty }
    static var appearance: LyricsAppearance { load("appearance", as: LyricsAppearance.self) ?? .standard }
    static var lyricsCache: LyricsCache { load("lyrics-cache-v1", as: LyricsCache.self) ?? .init() }
    static func rememberLyrics(_ lines: [LyricLine], for track: Playback) throws {
        var cache = lyricsCache
        cache.remember(lines, for: track, at: Date())
        try save(cache, key: "lyrics-cache-v1")
    }

    static func commit(_ candidate: LyricsSnapshot, requestedAt: Date) throws -> LyricsSnapshot {
        let latest = snapshot
        guard candidate.supersedes(latest, requestedAt: requestedAt) else { return latest }
        try save(candidate, key: "snapshot")
        return candidate
    }

    enum StoreError: LocalizedError {
        case failed(OSStatus)
        var errorDescription: String? {
            switch self {
            case .failed(let status): return "Could not save login or widget data (Keychain \(status)). Re-sign while keeping the widget extension and shared keychain access."
            }
        }
    }
}
