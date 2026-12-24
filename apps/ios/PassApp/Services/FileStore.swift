import CryptoKit
import Foundation

/// Un fichier chiffré par pièce jointe, avec la clé du coffre. Rien n'est lisible quand il est verrouillé.
enum FileStore {
    static let limit = 200 * 1024 * 1024

    private static func directory() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("vault-files", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func write(_ data: Data, id: String, session: LocalVault.Session) throws {
        guard let sealed = try AES.GCM.seal(data, using: session.key, authenticating: Data(id.utf8)).combined else { throw CocoaError(.fileWriteUnknown) }
        try sealed.write(to: directory().appendingPathComponent(id), options: [.atomic, .completeFileProtection])
    }

    static func read(_ file: VaultAttachment, session: LocalVault.Session) throws -> Data {
        // Les coffres importés du bureau gardent le contenu dans l'entrée.
        if !file.data.isEmpty, let data = Data(base64Encoded: file.data) { return data }
        let sealed = try Data(contentsOf: directory().appendingPathComponent(file.id))
        return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: session.key, authenticating: Data(file.id.utf8))
    }

    /// Supprime les fichiers qui n'appartiennent plus à aucune entrée.
    static func clean(keeping entries: [VaultEntry]) {
        guard let folder = try? directory(), let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let kept = Set(entries.flatMap { $0.attachments.map(\.id) })
        for name in names where !kept.contains(name) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
    }

    // MARK: Lecture par Aperçu (Word, Excel…)

    private static var temporary: URL { FileManager.default.temporaryDirectory.appendingPathComponent("lecture", isDirectory: true) }

    /// Aperçu d'Apple ne lit que des fichiers : copie protégée par iOS, effacée à la fermeture.
    static func temporaryCopy(_ data: Data, name: String) throws -> URL {
        let folder = temporary.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func eraseTemporaryCopies() { try? FileManager.default.removeItem(at: temporary) }
}
