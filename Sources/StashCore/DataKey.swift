import CryptoKit
import Foundation
import Security

/// The history key: 256 random bits in the login keychain, created on the
/// first write. The index and every image blob are sealed with AES-GCM under
/// keys derived from it with HKDF (one per purpose, also bound in as
/// associated data, so one sealed file can't be swapped for another).
///
/// The item is a non-synchronizable generic password that asks for
/// `WhenUnlockedThisDeviceOnly`. The data-protection keychain, which honors
/// that attribute, needs a provisioned keychain-access-groups entitlement
/// (unprovisioned apps get -34018), so the item lives in the file-based login
/// keychain: never synced to iCloud, readable only while it's unlocked.
///
/// Unlike Disk Atlas (which goes through /usr/bin/security with an any-app
/// ACL), the item is created through the Security API, so its ACL trusts only
/// the creating app's designated requirement. With a stable Apple Development
/// signature that survives rebuilds; any other app gets a keychain prompt.
public final class DataKey {
    public let service: String
    public let account = "history"
    private let lock = NSLock()
    private var cached: SymmetricKey?
    private var failedAt: Date?

    public init(service: String) { self.service = service }

    /// File header: magic + AES.GCM combined (nonce | ciphertext | tag).
    public static let magic = Array("STASHENC1\n".utf8)
    public static func isSealed(_ data: Data) -> Bool { data.starts(with: magic) }

    /// nil when the keychain can't provide a key. Callers must not fall back to plaintext.
    public func seal(_ plain: Data, purpose: String) -> Data? {
        guard let key = key(for: purpose, create: true),
              let box = try? AES.GCM.seal(plain, using: key, authenticating: Data(purpose.utf8)),
              let combined = box.combined else { return nil }
        return Data(Self.magic) + combined
    }

    public enum OpenError: Error, Equatable { case notSealed, noKey, keychainUnavailable, wrongKeyOrDamaged }

    public func open(_ sealed: Data, purpose: String) -> Result<Data, OpenError> {
        guard Self.isSealed(sealed) else { return .failure(.notSealed) }
        let master: SymmetricKey
        switch lookup() {
        case .found(let k): master = k
        case .missing: return .failure(.noKey)
        case .failed: return .failure(.keychainUnavailable)
        }
        guard let box = try? AES.GCM.SealedBox(combined: Data(sealed.dropFirst(Self.magic.count))),
              let plain = try? AES.GCM.open(box, using: derive(master, purpose), authenticating: Data(purpose.utf8)) else {
            return .failure(.wrongKeyOrDamaged)
        }
        return .success(plain)
    }

    public func key(for purpose: String, create: Bool) -> SymmetricKey? {
        guard let master = master(create: create) else { return nil }
        return derive(master, purpose)
    }

    private func derive(_ master: SymmetricKey, _ purpose: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: master, salt: Data("Stash history-at-rest v1".utf8),
                               info: Data(purpose.utf8), outputByteCount: 32)
    }

    public var exists: Bool { if case .found = lookup() { return true } else { return false } }

    /// Removes the key. Everything sealed with it becomes unreadable.
    @discardableResult
    public func delete() -> Bool {
        lock.lock(); cached = nil; failedAt = nil; lock.unlock()
        let status = SecItemDelete(baseQuery() as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    // MARK: Keychain

    public enum Lookup { case found(SymmetricKey), missing, failed(OSStatus) }

    public func lookup() -> Lookup {
        lock.lock(); defer { lock.unlock() }
        if let cached { return .found(cached) }
        return readLocked()
    }

    private func master(create: Bool) -> SymmetricKey? {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        // A locked or refusing keychain is retried at most once a minute.
        if let failedAt, Date().timeIntervalSince(failedAt) < 60 { return nil }
        switch readLocked() {
        case .found(let key):
            return key
        case .missing:
            guard create else { return nil }
            let key = SymmetricKey(size: .bits256)
            var add = baseQuery()
            add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            add[kSecAttrLabel as String] = service
            add[kSecAttrDescription as String] = "Encrypts \(AppInfo.name)'s clipboard history on this Mac"
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess, case .found(let stored) = readLocked() else {
                failedAt = Date()
                return nil
            }
            return stored
        case .failed:
            failedAt = Date()
            return nil
        }
    }

    private func readLocked() -> Lookup {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = out as? Data, data.count == 32 else { return .failed(status) }
        let key = SymmetricKey(data: data)
        cached = key
        failedAt = nil
        return .found(key)
    }

    private func baseQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: false]
    }
}
