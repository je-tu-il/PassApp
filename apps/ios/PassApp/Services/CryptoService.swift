import CommonCrypto
import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// Encrypted local iOS vault. Its versioned envelope is separate from desktop interchange.
enum LocalVault {
    struct Session: Sendable {
        let key: SymmetricKey
        let salt: Data
    }

    private struct Envelope: Codable {
        let version: Int
        let salt: Data
        let sealed: Data
    }

    private enum VaultError: LocalizedError {
        case alreadyExists, malformed, password, random, keychain
        var errorDescription: String? {
            switch self {
            case .alreadyExists: "Un coffre existe déjà sur cet appareil."
            case .malformed: "Le fichier du coffre n’est pas lisible."
            case .password: "Mot de passe incorrect ou coffre endommagé."
            case .random: "Impossible d’initialiser le chiffrement."
            case .keychain: "Le déverrouillage biométrique est indisponible. Utilisez le mot de passe principal."
            }
        }
    }

    private static let keychainQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.passapp.ios.local-vault",
        kSecAttrAccount as String: "vault-key-v1"
    ]

    static var exists: Bool {
        guard let url = try? vaultURL() else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private static func vaultURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("local-vault.v1", isDirectory: false)
    }

    static func create(password: String) throws -> Session {
        guard !exists else { throw VaultError.alreadyExists }
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard status == errSecSuccess else { throw VaultError.random }
        let session = try derive(password: password, salt: salt)
        try save([], session: session)
        return session
    }

    static func unlock(password: String) throws -> (Session, [VaultEntry]) {
        let envelope = try readEnvelope()
        let session = try derive(password: password, salt: envelope.salt)
        return (session, try decrypt(envelope, using: session))
    }

    static func save(_ entries: [VaultEntry], session: Session) throws {
        let plaintext = try JSONEncoder().encode(entries)
        guard let sealed = try AES.GCM.seal(plaintext, using: session.key).combined else {
            throw VaultError.malformed
        }
        let data = try JSONEncoder().encode(Envelope(version: 1, salt: session.salt, sealed: sealed))
        #if os(iOS)
        try data.write(to: vaultURL(), options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: vaultURL(), options: .atomic)
        #endif
    }

    static func enableBiometrics(for session: Session) throws {
        removeBiometrics()
        guard let accessControl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                                                                  .biometryCurrentSet, nil) else {
            throw VaultError.keychain
        }
        var attributes = keychainQuery
        attributes[kSecAttrAccessControl as String] = accessControl
        attributes[kSecValueData as String] = session.key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw VaultError.keychain }
    }

    static var biometrics: LABiometryType {
        let context = LAContext()
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) ? context.biometryType : .none
    }

    static func removeBiometrics() {
        SecItemDelete(keychainQuery as CFDictionary)
    }

    static func unlockUsingBiometrics() throws -> (Session, [VaultEntry]) {
        let envelope = try readEnvelope()
        var query = keychainQuery
        let context = LAContext()
        context.localizedReason = "Déverrouiller votre coffre PassApp"
        query[kSecUseAuthenticationContext as String] = context
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let bytes = item as? Data, bytes.count == 32 else { throw VaultError.keychain }
        let session = Session(key: SymmetricKey(data: bytes), salt: envelope.salt)
        return (session, try decrypt(envelope, using: session))
    }

    private static func readEnvelope() throws -> Envelope {
        let data = try Data(contentsOf: vaultURL())
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard envelope.version == 1, envelope.salt.count == 16 else { throw VaultError.malformed }
        return envelope
    }

    private static func decrypt(_ envelope: Envelope, using session: Session) throws -> [VaultEntry] {
        let box = try AES.GCM.SealedBox(combined: envelope.sealed)
        let plaintext: Data
        do { plaintext = try AES.GCM.open(box, using: session.key) }
        catch { throw VaultError.password }
        return try JSONDecoder().decode([VaultEntry].self, from: plaintext)
    }

    private static func derive(password: String, salt: Data) throws -> Session {
        var key = Data(count: 32)
        let passwordLength = password.utf8.count
        let status = password.withCString { passwordPointer in
            salt.withUnsafeBytes { saltBytes in
                key.withUnsafeMutableBytes { output in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passwordPointer, passwordLength,
                                          saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000,
                                          output.bindMemory(to: UInt8.self).baseAddress, 32)
                }
            }
        }
        guard status == kCCSuccess else { throw VaultError.random }
        return Session(key: SymmetricKey(data: key), salt: salt)
    }
}
