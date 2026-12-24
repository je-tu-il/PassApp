import SwiftUI

struct ImportSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let done: ([VaultEntry]) -> Void
    @State private var picking = false
    @State private var found: [VaultEntry] = []
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Choisir le fichier exporté") { picking = true }
                    PasteButton(payloadType: String.self) { texts in
                        let text = texts.joined(separator: "\n")
                        Task { @MainActor in read(text) }
                    }
                } footer: {
                    Text("Chrome, Edge, Firefox, Mots de passe d'Apple, Bitwarden, 1Password, KeePass, LastPass, ou des liens otpauth. Efface le fichier exporté ensuite : il n'est pas chiffré.")
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                if !found.isEmpty {
                    Section("\(found.count) à importer") {
                        ForEach(found.prefix(6)) { entry in
                            HStack(spacing: 12) {
                                Badge(title: entry.title, size: 34)
                                VStack(alignment: .leading) {
                                    Text(entry.title).font(.headline)
                                    if !entry.username.isEmpty { Text(entry.username).font(.subheadline).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                if entry.totpSecret != nil { Image(systemName: "timer").foregroundStyle(.tint).accessibilityLabel("Avec code") }
                            }
                        }
                        if found.count > 6 { Text("et \(found.count - 6) autres").foregroundStyle(.secondary) }
                    }
                    Button("Tout importer") { done(found); dismiss() }.buttonStyle(PillButton()).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle("Importer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .json, .plainText]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8) { read(text) } else { problem = "Ce fichier n'est pas lisible." }
            }
        }
        .fontDesign(.rounded)
    }

    private func read(_ text: String) {
        found = VaultImporterHelper.parse(text: text)
        problem = found.isEmpty ? "Aucun mot de passe trouvé." : nil
    }
}
