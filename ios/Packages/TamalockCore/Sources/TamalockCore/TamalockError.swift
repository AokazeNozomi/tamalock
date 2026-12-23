import Foundation

public enum TamalockError: Error, LocalizedError, Equatable {
    case boxNotFound(String)
    case itemNotFound(String)
    case boxLocked(String)
    case invalidCredentials
    case missingRequiredFactor(String)
    case biometricsUnavailable(String)
    case biometricKeyMissing(String)
    case biometricAuthFailed(String)
    case corruptedContainer(String)
    case authenticationFailed
    case keyDerivationFailed
    case icloudUnavailable
    case storageError(String)
    case invalidArgument(String)

    public var errorDescription: String? {
        switch self {
        case .boxNotFound(let id):
            return "Box not found: \(id)"
        case .itemNotFound(let id):
            return "Item not found: \(id)"
        case .boxLocked(let id):
            return "Box is locked: \(id)"
        case .invalidCredentials:
            return "Invalid password, key file, or biometric credential."
        case .missingRequiredFactor(let detail):
            return "Missing required unlock factor: \(detail)"
        case .biometricsUnavailable(let detail):
            return "Biometrics unavailable: \(detail)"
        case .biometricKeyMissing(let detail):
            return "Biometric key not found on this device: \(detail)"
        case .biometricAuthFailed(let detail):
            return "Biometric authentication failed: \(detail)"
        case .corruptedContainer(let detail):
            return "Encrypted file is corrupted: \(detail)"
        case .authenticationFailed:
            return "Decryption integrity check failed."
        case .keyDerivationFailed:
            return "Failed to derive encryption key."
        case .icloudUnavailable:
            return "iCloud Drive is not signed in or available on this device."
        case .storageError(let detail):
            return "Storage error: \(detail)"
        case .invalidArgument(let detail):
            return "Invalid argument: \(detail)"
        }
    }
}
