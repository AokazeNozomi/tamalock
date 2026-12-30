import CryptoKit
import Darwin
import Foundation
import Security

/// Persists ephemeral unlocked Box Master Keys across the main app and its Apple App Extensions
/// (File Provider, File Provider UI, and Share Extension) via a shared Data Protection Keychain
/// Access Group. Keys are bound to the current OS boot session UUID and a bounded TTL, and are
/// wiped immediately on lock, cold launch, or termination.
public final class SharedSessionKeyStore: @unchecked Sendable {
    public static let defaultService = "com.aokazenozomi.tamalock.session"
    public static let defaultLabelService = "com.aokazenozomi.tamalock.boxlabel"
    public static let defaultDirtyDomainsKey = "com.aokazenozomi.tamalock.fp.dirtyDomains.v1"
    public static let sharedAccessGroupSuffix = "com.aokazenozomi.tamalock.shared"
    public static let maxSessionTTLSeconds: Int64 = 12 * 3600

    private static let recordMagicV1: [UInt8] = Array("TMSS1".utf8)
    private static let recordMagicV2: [UInt8] = Array("TMSS2".utf8)
    private static let bootFieldLength = 36
    private static let bootTimeToleranceSeconds: Int64 = 15
    private static let encodedRecordLength = 5 + 36 + 8 + CryptoPrimitives.keyLength

    private let service: String
    private let labelService: String
    private let accessGroup: String?
    private let dirtyDomainsDefaults: UserDefaults
    private let dirtyLock = NSLock()

    public init(
        service: String = SharedSessionKeyStore.defaultService,
        labelService: String = SharedSessionKeyStore.defaultLabelService,
        accessGroup: String? = SharedSessionKeyStore.resolveDefaultAccessGroup(),
        dirtyDomainsDefaults: UserDefaults? = nil
    ) {
        self.service = service
        self.labelService = labelService
        self.accessGroup = accessGroup
        self.dirtyDomainsDefaults = dirtyDomainsDefaults
            ?? UserDefaults(suiteName: AppleContainerIdentity.resolveAppGroupIdentifier())
            ?? .standard
    }

    public static func resolveDefaultAccessGroup() -> String? {
        AppleContainerIdentity.resolveKeychainAccessGroup()
    }

    private static func currentBootSessionUUID() -> Data? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var raw = Data(count: max(size, 64))
        let rc = raw.withUnsafeMutableBytes { buf -> Int32 in
            var s = buf.count
            return sysctlbyname("kern.bootsessionuuid", buf.baseAddress, &s, nil, 0)
        }
        guard rc == 0,
              let decoded = String(data: raw, encoding: .utf8)?
                .trimmingCharacters(in: CharacterSet.controlCharacters.union(.whitespacesAndNewlines)),
              !decoded.isEmpty else {
            return nil
        }
        var bytes = Array(decoded.utf8.prefix(bootFieldLength))
        while bytes.count < bootFieldLength { bytes.append(0x30) }
        return Data(bytes)
    }

    /// iOS 18+ App Sandbox fallback (`kern.bootsessionuuid` returns EPERM on
    /// physical iOS 18+/26+ devices, while `KERN_BOOTTIME` remains accessible).
    private static func currentBootTimeSeconds() -> Int64? {
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        var bt = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctl(&mib, 2, &bt, &size, nil, 0) == 0, bt.tv_sec > 0 else {
            return nil
        }
        return Int64(bt.tv_sec)
    }

    private func baseQuery(service: String, account: String? = nil) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
        if let account { q[kSecAttrAccount as String] = account }
        #if os(macOS)
        q[kSecUseDataProtectionKeychain as String] = true
        #endif
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    private func encodeSessionRecord(_ key: SymmetricKey) throws -> Data {
        var payload = Data(capacity: Self.encodedRecordLength)
        if let bootUUID = Self.currentBootSessionUUID() {
            payload.append(contentsOf: Self.recordMagicV1)
            payload.append(bootUUID)
        } else if let bootSec = Self.currentBootTimeSeconds() {
            payload.append(contentsOf: Self.recordMagicV2)
            var bootBE = bootSec.bigEndian
            withUnsafeBytes(of: &bootBE) { payload.append(contentsOf: $0) }
            payload.append(contentsOf: [UInt8](repeating: 0, count: Self.bootFieldLength - 8))
        } else {
            throw TamalockError.storageError("Unable to determine OS boot session identity.")
        }
        var nowBE = Int64(Date().timeIntervalSince1970).bigEndian
        withUnsafeBytes(of: &nowBE) { payload.append(contentsOf: $0) }
        key.withUnsafeBytes { payload.append(contentsOf: $0) }
        return payload
    }

    private func decodeSessionRecord(_ data: Data) -> SymmetricKey? {
        guard data.count == Self.encodedRecordLength else { return nil }
        let magic = [UInt8](data.prefix(5))
        if magic == Self.recordMagicV1 {
            guard let currentBoot = Self.currentBootSessionUUID() else { return nil }
            let storedBoot = data.subdata(in: 5..<(5 + Self.bootFieldLength))
            guard storedBoot == currentBoot else { return nil }
        } else if magic == Self.recordMagicV2 {
            guard let currentBootSec = Self.currentBootTimeSeconds() else { return nil }
            let storedBootSec = data.subdata(in: 5..<13).withUnsafeBytes {
                Int64(bigEndian: $0.load(as: Int64.self))
            }
            guard abs(storedBootSec - currentBootSec) <= Self.bootTimeToleranceSeconds else {
                return nil
            }
        } else {
            return nil
        }
        let tsStart = 5 + Self.bootFieldLength
        let createdAt = data.subdata(in: tsStart..<(tsStart + 8)).withUnsafeBytes {
            Int64(bigEndian: $0.load(as: Int64.self))
        }
        let now = Int64(Date().timeIntervalSince1970)
        guard createdAt <= now + 60, (now - createdAt) <= Self.maxSessionTTLSeconds else {
            return nil
        }
        var keyBytes = data.subdata(in: (tsStart + 8)..<Self.encodedRecordLength)
        defer { CryptoPrimitives.secureZero(&keyBytes) }
        return SymmetricKey(data: keyBytes)
    }

    public func storeMasterKey(_ key: SymmetricKey, forBoxId boxId: String) throws {
        // Persist opaque dirty-domain marker BEFORE adding the session key so
        // reboot, TTL expiry, or interrupted quit eviction always evicts the domain.
        markDomainDirty(boxId: boxId)
        removeMasterKey(forBoxId: boxId)
        var encoded = try encodeSessionRecord(key)
        defer { CryptoPrimitives.secureZero(&encoded) }
        var query = baseQuery(service: service, account: account(for: boxId))
        query[kSecValueData as String] = encoded
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw TamalockError.storageError("Failed to persist session key (OSStatus \(status)).")
        }
    }

    // MARK: - Opaque Dirty-Domain Eviction Markers (UUIDs Only, Zero Plaintext)

    public func markDomainDirty(boxId: String) {
        let normalized = boxId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        dirtyLock.lock()
        defer { dirtyLock.unlock() }
        var set = Set(dirtyDomainsDefaults.stringArray(forKey: Self.defaultDirtyDomainsKey) ?? [])
        if set.insert(normalized).inserted {
            dirtyDomainsDefaults.set(set.sorted(), forKey: Self.defaultDirtyDomainsKey)
        }
    }

    public func dirtyDomainBoxIds() -> Set<String> {
        dirtyLock.lock()
        defer { dirtyLock.unlock() }
        let raw = dirtyDomainsDefaults.stringArray(forKey: Self.defaultDirtyDomainsKey) ?? []
        return Set(raw.map { $0.lowercased() }.filter { !$0.isEmpty })
    }

    public func clearDomainDirty(boxId: String) {
        let normalized = boxId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        dirtyLock.lock()
        defer { dirtyLock.unlock() }
        var set = Set((dirtyDomainsDefaults.stringArray(forKey: Self.defaultDirtyDomainsKey) ?? []).map { $0.lowercased() })
        guard set.remove(normalized) != nil else { return }
        if set.isEmpty {
            dirtyDomainsDefaults.removeObject(forKey: Self.defaultDirtyDomainsKey)
        } else {
            dirtyDomainsDefaults.set(set.sorted(), forKey: Self.defaultDirtyDomainsKey)
        }
    }

    public func loadMasterKey(forBoxId boxId: String) -> SymmetricKey? {
        var query = baseQuery(service: service, account: account(for: boxId))
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, var data = result as? Data else {
            return nil
        }
        result = nil
        defer { CryptoPrimitives.secureZero(&data) }
        guard let key = decodeSessionRecord(data) else {
            // Stale boot session or expired TTL — purge immediately.
            removeMasterKey(forBoxId: boxId)
            return nil
        }
        return key
    }

    /// Lists all `boxId`s that currently have a valid (current-boot, non-expired)
    /// shared unlock session in Keychain.
    public func activeUnlockedBoxIds() -> Set<String> {
        var query = baseQuery(service: service)
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let rows = result as? [[String: Any]] else {
            return []
        }
        var active = Set<String>()
        for row in rows {
            guard let acct = row[kSecAttrAccount as String] as? String,
                  acct.hasPrefix("session."),
                  var data = row[kSecValueData as String] as? Data else { continue }
            defer { CryptoPrimitives.secureZero(&data) }
            let boxId = String(acct.dropFirst("session.".count)).lowercased()
            if decodeSessionRecord(data) != nil {
                active.insert(boxId)
            } else {
                removeMasterKey(forBoxId: boxId)
            }
        }
        return active
    }

    public func removeMasterKey(forBoxId boxId: String) {
        let query = baseQuery(service: service, account: account(for: boxId))
        SecItemDelete(query as CFDictionary)
    }

    public func removeAllMasterKeys() {
        let query = baseQuery(service: service)
        SecItemDelete(query as CFDictionary)
    }

    private func account(for boxId: String) -> String {
        "session.\(boxId.lowercased())"
    }

    // MARK: - Device-Local Box Display Labels (Zero Plaintext in .tamalock / iCloud)

    public func storeBoxLabel(_ name: String, forBoxId boxId: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        removeBoxLabel(forBoxId: boxId)
        var query = baseQuery(service: labelService, account: boxId.lowercased())
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        _ = SecItemAdd(query as CFDictionary, nil)
    }

    public func loadBoxLabel(forBoxId boxId: String) -> String? {
        var query = baseQuery(service: labelService, account: boxId.lowercased())
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let label = String(data: data, encoding: .utf8),
              !label.isEmpty else {
            return nil
        }
        return label
    }

    public func loadAllBoxLabels() -> [String: String] {
        var query = baseQuery(service: labelService)
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let rows = result as? [[String: Any]] else {
            return [:]
        }
        var labels: [String: String] = [:]
        for row in rows {
            guard let account = row[kSecAttrAccount as String] as? String,
                  let data = row[kSecValueData as String] as? Data,
                  let name = String(data: data, encoding: .utf8),
                  !name.isEmpty else { continue }
            labels[account] = name
        }
        return labels
    }

    public func removeBoxLabel(forBoxId boxId: String) {
        let query = baseQuery(service: labelService, account: boxId.lowercased())
        SecItemDelete(query as CFDictionary)
    }
}
