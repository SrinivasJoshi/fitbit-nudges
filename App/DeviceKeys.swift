import Foundation
import Security

struct DeviceKeys: Codable {
    struct Key: Codable { let key: String; let keyId: UInt32 }
    let keys: [String: Key]
    var ordered: [Key] { [keys["primaryKey"], keys["secondaryKey"]].compactMap { $0 } }
    func validate() throws {
        guard ordered.count == 2, ordered[0].keyId != ordered[1].keyId,
              ordered.allSatisfy({ Data(base64Encoded: $0.key)?.count == 16 }) else { throw Failure.invalid }
    }
    enum Failure: Error { case invalid, keychain }
    static let service = "com.medpar.air.companion.device-keys"
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                              kSecAttrService as String: service, kSecAttrAccount as String: "air"]

    /// Validates an imported key file in memory and stores it straight in the
    /// Keychain. Nothing is written to disk.
    static func store(_ data: Data) throws {
        let keys = try JSONDecoder().decode(DeviceKeys.self, from: data); try keys.validate()
        let normalized = try JSONEncoder().encode(keys)
        let update = SecItemUpdate(base as CFDictionary, [kSecValueData as String: normalized,
                                   kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as CFDictionary)
        if update == errSecItemNotFound {
            var add = base; add[kSecValueData as String] = normalized
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
        } else if update != errSecSuccess { throw Failure.keychain }
    }

    static func load() throws -> DeviceKeys {
        // Keychain first: it stays readable while locked (after first unlock).
        var query = base; query[kSecReturnData as String] = true
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data {
            let keys = try JSONDecoder().decode(DeviceKeys.self, from: data); try keys.validate()
            migrateAccessibility(base)
            return keys
        }
        // Legacy: a key file left in Documents by older builds is moved in once.
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("device-keys.json")
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            let data = try Data(contentsOf: url)
            let keys = try JSONDecoder().decode(DeviceKeys.self, from: data); try keys.validate()
            let normalized = try JSONEncoder().encode(keys)
            let update = SecItemUpdate(base as CFDictionary, [kSecValueData as String: normalized] as CFDictionary)
            if update == errSecItemNotFound {
                var add = base; add[kSecValueData as String] = normalized
                add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
            } else if update != errSecSuccess { throw Failure.keychain }
            try FileManager.default.removeItem(at: url)
            return keys
        }
        throw Failure.keychain
    }
    /// Background alerts (calls, step checks, Shortcuts) can run while the
    /// iPhone is locked. Keys stay device-only and become readable after the
    /// first unlock following a restart, instead of only while unlocked.
    private static func migrateAccessibility(_ base: [String: Any]) {
        let flag = "deviceKeysAfterFirstUnlock"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        let status = SecItemUpdate(base as CFDictionary, [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as CFDictionary)
        if status == errSecSuccess { UserDefaults.standard.set(true, forKey: flag) }
    }
}
