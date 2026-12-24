import Foundation
import CryptoKit
import LocalAuthentication
import Security

/// Errors thrown by the encrypted vault service.
enum VaultError: LocalizedError {
    case keychainFailure(OSStatus)
    case encryptionFailed
    case decryptionFailed
    case biometricsUnavailable
    case authenticationFailed

    var errorDescription: String? {
        switch self {
        case .keychainFailure(let status): return "Keychain error (\(status))."
        case .encryptionFailed: return "Unable to encrypt document data."
        case .decryptionFailed: return "Unable to decrypt document data."
        case .biometricsUnavailable: return "Face ID / Touch ID is not available on this device."
        case .authenticationFailed: return "Authentication failed. Please try again."
        }
    }
}

/// Manages AES-GCM file encryption with a Keychain-backed 256-bit key,
/// salted SHA-256 PIN passcode storage, and Face ID / Touch ID unlock via LocalAuthentication.
final class VaultCryptoService: @unchecked Sendable {
    static let shared = VaultCryptoService()

    private let keyAccount = "com.doclens.vault.masterkey"
    private let pinHashAccount = "com.doclens.vault.pinhash"
    private let pinSaltAccount = "com.doclens.vault.pinsalt"
    private let serviceName = "com.doclens.security"

    private init() {}

    // MARK: - AES-GCM Encryption

    func encrypt(_ data: Data) throws -> Data {
        let key = try loadOrCreateSymmetricKey()
        guard let sealed = try? AES.GCM.seal(data, using: key).combined else {
            throw VaultError.encryptionFailed
        }
        return sealed
    }

    func decrypt(_ encryptedData: Data) throws -> Data {
        let key = try loadOrCreateSymmetricKey()
        guard let box = try? AES.GCM.SealedBox(combined: encryptedData),
              let plaintext = try? AES.GCM.open(box, using: key) else {
            throw VaultError.decryptionFailed
        }
        return plaintext
    }

    private func loadOrCreateSymmetricKey() throws -> SymmetricKey {
        if let existing = readKeychainData(account: keyAccount), existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        let newKey = SymmetricKey(size: .bits256)
        let raw = newKey.withUnsafeBytes { Data($0) }
        try saveKeychainData(raw, account: keyAccount)
        return newKey
    }

    // MARK: - Passcode PIN (Salted SHA-256 in Keychain)

    var hasPasscode: Bool {
        readKeychainData(account: pinHashAccount) != nil
    }

    func setPasscode(_ pin: String) throws {
        var saltBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes)
        let salt = Data(saltBytes)
        let digest = hash(pin: pin, salt: salt)
        try saveKeychainData(salt, account: pinSaltAccount)
        try saveKeychainData(digest, account: pinHashAccount)
    }

    func verifyPasscode(_ pin: String) -> Bool {
        guard let salt = readKeychainData(account: pinSaltAccount),
              let storedHash = readKeychainData(account: pinHashAccount) else {
            return false
        }
        return hash(pin: pin, salt: salt) == storedHash
    }

    func removePasscode() {
        deleteKeychainItem(account: pinHashAccount)
        deleteKeychainItem(account: pinSaltAccount)
    }

    private func hash(pin: String, salt: Data) -> Data {
        var input = salt
        input.append(Data(pin.utf8))
        let digest = SHA256.hash(data: input)
        return Data(digest)
    }

    // MARK: - Biometric Authentication

    var biometryLabel: String {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return "Passcode"
        }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }

    var canUseBiometrics: Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    func authenticateWithBiometricsOrDevicePasscode(reason: String = "Unlock your encrypted DocLens Vault") async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?
        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
            ? .deviceOwnerAuthenticationWithBiometrics
            : .deviceOwnerAuthentication

        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(policy, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    // MARK: - Keychain Helpers

    private func saveKeychainData(_ data: Data, account: String) throws {
        deleteKeychainItem(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw VaultError.keychainFailure(status)
        }
    }

    private func readKeychainData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return data
    }

    private func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
