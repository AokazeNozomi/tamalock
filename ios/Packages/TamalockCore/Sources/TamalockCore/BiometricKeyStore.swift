import Foundation
import LocalAuthentication
import Security

public protocol BiometricKeyStoring: Sendable {
    func availableBiometry() -> BiometryKind
    func createSecret(account: String) throws -> Data
    func fetchSecret(account: String, reason: String) throws -> Data
    func deleteSecret(account: String)
}

/// Hardware-backed Keychain storage using Secure Enclave / biometryCurrentSet access control.
public final class KeychainBiometricKeyStore: BiometricKeyStoring, @unchecked Sendable {
    private let service: String
    private let accessGroup: String?

    public init(
        service: String = "com.aokazenozomi.tamalock.biometric",
        accessGroup: String? = SharedSessionKeyStore.resolveDefaultAccessGroup()
    ) {
        self.service = service
        self.accessGroup = accessGroup
    }

    public func availableBiometry() -> BiometryKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        switch context.biometryType {
        case .faceID:
            return .faceID
        case .touchID:
            return .touchID
        case .opticID:
            return .opticID
        case .none:
            return .none
        @unknown default:
            return .none
        }
    }

    public func createSecret(account: String) throws -> Data {
        let context = LAContext()
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
            throw TamalockError.biometricsUnavailable(
                authError?.localizedDescription ?? "Face ID or Touch ID is not enrolled."
            )
        }

        deleteSecret(account: account)
        var secret = try CryptoPrimitives.randomBytes(count: CryptoPrimitives.hybridSeedLength)
        var stored = false
        defer {
            if !stored { CryptoPrimitives.secureZero(&secret) }
        }

        var cfError: Unmanaged<CFError>?
        guard let accessControl = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .biometryCurrentSet,
            &cfError
        ) else {
            let msg = cfError?.takeRetainedValue().localizedDescription ?? "Access control failed."
            throw TamalockError.biometricsUnavailable(msg)
        }

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: secret,
            kSecAttrAccessControl as String: accessControl,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }

        // Fail closed: NEVER strip `.biometryCurrentSet` or downgrade to the
        // legacy unprotected macOS login keychain.
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw TamalockError.storageError("Failed to store biometric key in Data Protection Keychain (OSStatus \(status)).")
        }
        stored = true
        return secret
    }

    public func fetchSecret(account: String, reason: String) throws -> Data {
        let context = LAContext()
        context.localizedReason = reason
        context.localizedFallbackTitle = "" // Prevent silently bypassing biometrics via passcode

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, data.count == CryptoPrimitives.hybridSeedLength else {
                throw TamalockError.invalidCredentials
            }
            return data
        case errSecUserCanceled:
            throw TamalockError.biometricAuthFailed("Biometric authentication was cancelled.")
        case errSecAuthFailed:
            throw TamalockError.biometricAuthFailed("Biometric authentication failed.")
        case errSecItemNotFound:
            throw TamalockError.biometricKeyMissing(account)
        default:
            throw TamalockError.biometricAuthFailed("Keychain error (OSStatus \(status)).")
        }
    }

    public func deleteSecret(account: String) {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any
        ]
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        SecItemDelete(query as CFDictionary)
    }
}

/// Deterministic in-memory biometric key store for unit tests.
public final class InMemoryBiometricKeyStore: BiometricKeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var secrets: [String: Data] = [:]
    public var simulatedBiometry: BiometryKind
    public var shouldFailAuth: Bool = false

    public init(simulatedBiometry: BiometryKind = .faceID) {
        self.simulatedBiometry = simulatedBiometry
    }

    public func availableBiometry() -> BiometryKind {
        simulatedBiometry
    }

    public func createSecret(account: String) throws -> Data {
        guard simulatedBiometry != .none else {
            throw TamalockError.biometricsUnavailable("Simulated biometrics disabled.")
        }
        let secret = try CryptoPrimitives.randomBytes(count: CryptoPrimitives.hybridSeedLength)
        lock.lock()
        secrets[account] = secret
        lock.unlock()
        return secret
    }

    public func fetchSecret(account: String, reason: String) throws -> Data {
        guard simulatedBiometry != .none else {
            throw TamalockError.biometricsUnavailable("Simulated biometrics disabled.")
        }
        if shouldFailAuth {
            throw TamalockError.biometricAuthFailed("Simulated auth failure.")
        }
        lock.lock()
        defer { lock.unlock() }
        guard let data = secrets[account] else {
            throw TamalockError.biometricKeyMissing(account)
        }
        return data
    }

    public func deleteSecret(account: String) {
        lock.lock()
        secrets.removeValue(forKey: account)
        lock.unlock()
    }
}
