import SwiftUI
import UniformTypeIdentifiers

/// L'état du coffre ouvert. Verrouiller efface tout de la mémoire.
@MainActor
final class VaultModel: ObservableObject {
    @Published private(set) var exists = LocalVault.exists
    @Published private(set) var entries: [VaultEntry] = []
    @Published private(set) var session: LocalVault.Session?
    @Published private(set) var busy = false
    @Published var unlockError: String?
    @Published var problem: String?
    @Published private(set) var copied: String?
    @Published private(set) var biometrics = UserDefaults.standard.bool(forKey: "localVaultBiometricsV1")

    var locked: Bool { session == nil }
    /// Une fiche en cours d'écriture : on laisse le temps d'aller copier un code ailleurs.
    var editing = false
    /// Verrouillé avec le bouton : Face ID attend qu'on le demande.
    private(set) var lockedByHand = false
    private var leftAt: Date?
    private var refused: Bool {
        get { UserDefaults.standard.bool(forKey: "biometricsRefused") }
        set { UserDefaults.standard.set(newValue, forKey: "biometricsRefused") }
    }

    var folders: [String] {
        Array(Set(entries.compactMap(\.folder).filter { !$0.isEmpty })).sorted()
    }

    // MARK: Ouvrir et fermer

    func create(password: String, biometrics wanted: Bool) {
        run { (try LocalVault.create(password: password), []) } then: { [weak self] in
            self?.exists = true
            self?.setBiometrics(wanted)
        }
    }

    func unlock(password: String) {
        run { try LocalVault.unlock(password: password) } then: { [weak self] in
            // Face ID est actif par défaut, sauf si la personne l'a coupé elle-même.
            guard let self, !self.biometrics, !self.refused, LocalVault.biometrics != .none else { return }
            self.setBiometrics(true)
        }
    }

    func unlockWithBiometrics() {
        run { try LocalVault.unlockUsingBiometrics() } then: {}
    }

    private func run(_ work: @escaping @Sendable () throws -> (LocalVault.Session, [VaultEntry]), then finish: @escaping @MainActor () -> Void) {
        guard !busy else { return }
        busy = true
        unlockError = nil
        Task {
            defer { busy = false }
            do {
                let (session, entries) = try await Task.detached(priority: .userInitiated) { try work() }.value
                self.session = session
                self.entries = entries
                finish()
            } catch { unlockError = error.localizedDescription }
        }
    }

    func lock(byHand: Bool = false) {
        lockedByHand = byHand
        session = nil
        entries = []
        copied = nil
        editing = false
        FileStore.eraseTemporaryCopies()
        LocalVault.eraseTemporaryBackups()
    }

    func phaseChanged(_ phase: ScenePhase) {
        if phase == .background {
            lockedByHand = false
            if editing { leftAt = Date() } else { lock() }
        } else if phase == .active, let left = leftAt {
            leftAt = nil
            if Date().timeIntervalSince(left) > 120 { lock() }
        }
    }

    func setBiometrics(_ wanted: Bool) {
        refused = !wanted
        var on = false
        if wanted, let session {
            do { try LocalVault.enableBiometrics(for: session); on = true } catch { problem = error.localizedDescription }
        } else {
            LocalVault.removeBiometrics()
        }
        biometrics = on
        UserDefaults.standard.set(on, forKey: "localVaultBiometricsV1")
    }

    // MARK: Fiches

    @discardableResult
    func save(_ entry: VaultEntry, files: [String: Data] = [:]) -> Bool {
        guard let session else { return false }
        var entry = entry
        entry.updatedAt = UInt64(Date().timeIntervalSince1970)
        do {
            for (id, data) in files { try FileStore.write(data, id: id, session: session) }
        } catch {
            problem = "Impossible d'enregistrer le fichier. Vérifie la place disponible."
            return false
        }
        var list = entries
        if let index = list.firstIndex(where: { $0.id == entry.id }) { list[index] = entry } else { list.insert(entry, at: 0) }
        return store(list)
    }

    func delete(_ entry: VaultEntry) { store(entries.filter { $0.id != entry.id }) }

    func add(_ imported: [VaultEntry]) {
        var known = Set(entries.map(\.id))
        store(imported.filter { known.insert($0.id).inserted } + entries)
    }

    func read(_ file: VaultAttachment) -> Data? {
        guard let session, let data = try? FileStore.read(file, session: session) else {
            problem = "Ce fichier n'est pas lisible."
            return nil
        }
        return data
    }

    @discardableResult
    private func store(_ list: [VaultEntry]) -> Bool {
        guard let session else { return false }
        do {
            try LocalVault.save(list, session: session)
            entries = list
            FileStore.clean(keeping: list)
            return true
        } catch {
            problem = "Impossible d'enregistrer. Vérifie la place disponible."
            return false
        }
    }

    /// Copie sur cet appareil seulement, effacée après 30 secondes.
    func copy(_ text: String, _ label: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(30)])
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation { copied = label }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copied == label { withAnimation { copied = nil } }
        }
    }
}
