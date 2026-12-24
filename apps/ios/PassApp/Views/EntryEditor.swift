import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct EntryEditor: View {
    @EnvironmentObject private var vault: VaultModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: VaultEntry
    @State private var parts: Set<Template.Part>
    @State private var files: [String: Data] = [:]
    @State private var photos: [PhotosPickerItem] = []
    @State private var pickingPhotos = false
    @State private var pickingFiles = false
    @State private var scanning = false
    @State private var secretText: String
    @State private var shown = false
    @State private var problem: String?
    @FocusState private var naming: Bool
    let isNew: Bool

    init(entry: VaultEntry, parts: Set<Template.Part>, isNew: Bool) {
        var parts = parts
        if !isNew {
            if !entry.username.isEmpty { parts.insert(.username) }
            if entry.password != nil { parts.insert(.password) }
            if entry.totpSecret != nil { parts.insert(.otp) }
            if entry.url != nil { parts.insert(.url) }
            if entry.notes != nil { parts.insert(.notes) }
            if !entry.attachments.isEmpty { parts.insert(.files) }
        }
        _draft = State(initialValue: entry)
        _parts = State(initialValue: parts)
        _secretText = State(initialValue: entry.totpSecret ?? "")
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Nom", text: $draft.title).font(.title3.weight(.bold)).focused($naming) }
                if parts.contains(.username) || parts.contains(.password) || parts.contains(.url) { account }
                if parts.contains(.otp) { otp }
                if !draft.fields.isEmpty {
                    Section {
                        ForEach($draft.fields) { FieldEditor(field: $0) }
                            .onDelete { draft.fields.remove(atOffsets: $0) }
                    } footer: { Text("Glisse une ligne vers la gauche pour la retirer.") }
                }
                if parts.contains(.files) { attachments }
                if parts.contains(.notes) {
                    Section(draft.itemType == "note" ? "" : "Note") {
                        TextField("Écris ici", text: text(\.notes), axis: .vertical).lineLimit(4...)
                    }
                }
                Section { addMenu }
                Section {
                    TextField("Dossier (facultatif)", text: text(\.folder))
                    if !vault.folders.isEmpty {
                        Menu("Choisir un dossier existant") { ForEach(vault.folders, id: \.self) { name in Button(name) { draft.folder = name } } }
                    }
                }
                if let problem { Section { Text(problem).foregroundStyle(.red) } }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle(isNew ? "Nouvelle fiche" : "Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", action: save).disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .photosPicker(isPresented: $pickingPhotos, selection: $photos, maxSelectionCount: 20)
            .fileImporter(isPresented: $pickingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true, onCompletion: importFiles)
            .sheet(isPresented: $scanning) { ScannerView { secretText = $0; readSecret(); scanning = false } }
            .onChange(of: photos) { items in
                guard !items.isEmpty else { return }
                photos = []
                Task { await importPhotos(items) }
            }
        }
        .fontDesign(.rounded)
        .interactiveDismissDisabled()
        .onAppear { vault.editing = true; naming = isNew && draft.title.isEmpty }
        .onDisappear { vault.editing = false }
    }

    private func text(_ key: WritableKeyPath<VaultEntry, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: key] ?? "" }, set: { draft[keyPath: key] = $0.isEmpty ? nil : $0 })
    }

    private var account: some View {
        Section {
            if parts.contains(.username) {
                TextField("Identifiant ou e-mail", text: $draft.username)
                    .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if parts.contains(.password) {
                HStack {
                    Group {
                        if shown { TextField("Mot de passe", text: text(\.password)).monospaced() } else { SecureField("Mot de passe", text: text(\.password)) }
                    }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button { shown.toggle() } label: { Image(systemName: shown ? "eye.slash" : "eye").frame(width: 40, height: 40) }
                        .accessibilityLabel(shown ? "Masquer" : "Afficher")
                }
                Menu("Créer un mot de passe fort") {
                    Button("20 caractères") { generate(Password.strong()) }
                    Button("32 caractères") { generate(Password.strong(length: 32)) }
                    Button("Facile à taper") { generate(Password.easy()) }
                }
            }
            if parts.contains(.url) || draft.url != nil {
                TextField("Site web", text: text(\.url)).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        }
        .buttonStyle(.borderless)
    }

    private func generate(_ password: String) {
        draft.password = password
        shown = true
    }

    private var otp: some View {
        Section {
            if let code = OTP(secretText) {
                OTPView(otp: code, large: true) { vault.copy($0, "Code") }
                Button("Changer la clé", role: .destructive) { secretText = "" }
            } else {
                Button { scanning = true } label: { Label("Scanner le QR code", systemImage: "qrcode.viewfinder") }
                TextField("ou coller la clé", text: $secretText).textInputAutocapitalization(.characters).autocorrectionDisabled()
                if secretText.count > 7 { Text("Cette clé n'est pas valide.").foregroundStyle(.red) }
            }
        } header: { Text("Code à usage unique") } footer: {
            if OTP(secretText) == nil { Text("Le site l'affiche quand tu actives la double authentification.") }
        }
        .buttonStyle(.borderless)
        .onChange(of: secretText) { _ in readSecret() }
    }

    private func readSecret() {
        guard let code = OTP(secretText) else { draft.totpSecret = nil; return }
        draft.totpSecret = code.stored
        if draft.title.isEmpty { draft.title = code.issuer }
        if draft.username.isEmpty, !code.account.isEmpty { draft.username = code.account; parts.insert(.username) }
    }

    private var attachments: some View {
        Section("Fichiers et photos") {
            ForEach(draft.attachments) { file in
                HStack {
                    Text(file.name).lineLimit(1)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)).foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                for index in offsets { files[draft.attachments[index].id] = nil }
                draft.attachments.remove(atOffsets: offsets)
            }
            Button { pickingPhotos = true } label: { Label("Ajouter des photos", systemImage: "photo") }
            Button { pickingFiles = true } label: { Label("Ajouter des fichiers", systemImage: "doc") }
        }
    }

    private var addMenu: some View {
        Menu {
            Section { ForEach(Template.Part.allCases.filter { !parts.contains($0) }) { part in Button { withAnimation { _ = parts.insert(part) } } label: { Label(part.name, systemImage: part.icon) } } }
            Section { ForEach(Template.extras) { extra in Button(extra.label) { withAnimation { draft.fields.append(VaultField(extra.label, extra.kind)) } } } }
        } label: {
            Label("Ajouter un champ", systemImage: "plus.circle.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
        }
    }

    private func attach(_ data: Data, name: String, type: String) {
        guard data.count <= FileStore.limit else { problem = "« \(name) » dépasse 200 Mo."; return }
        let file = VaultAttachment(name: name, size: data.count, mimeType: type, data: "")
        files[file.id] = data
        draft.attachments.append(file)
        if draft.title.isEmpty { draft.title = (name as NSString).deletingPathExtension }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        let day = Date().formatted(.dateTime.day().month().year())
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { problem = "Une photo n'a pas pu être lue."; continue }
            let type = item.supportedContentTypes.first ?? .jpeg
            attach(data, name: "Photo du \(day) \(draft.attachments.count + 1).\(type.preferredFilenameExtension ?? "jpg")".replacingOccurrences(of: "/", with: "-"), type: type.preferredMIMEType ?? "image/jpeg")
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { problem = "« \(url.lastPathComponent) » n'a pas pu être lu."; continue }
            attach(data, name: url.lastPathComponent, type: UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream")
        }
    }

    private func save() {
        draft.fields.removeAll { $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if vault.save(draft, files: files) { dismiss() } else { problem = vault.problem; vault.problem = nil }
    }
}

private struct FieldEditor: View {
    @Binding var field: VaultField

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Nom du champ", text: $field.label).font(.subheadline).foregroundStyle(.secondary)
            TextField("Valeur", text: $field.value, axis: field.kind == .multiline ? .vertical : .horizontal)
                .keyboardType(keyboard)
                .textInputAutocapitalization(field.kind == .text ? .sentences : .never)
                .autocorrectionDisabled(field.kind != .text)
        }
    }

    private var keyboard: UIKeyboardType {
        switch field.kind {
        case .email: return .emailAddress
        case .phone: return .phonePad
        case .url: return .URL
        case .pin: return .numbersAndPunctuation
        default: return .default
        }
    }
}

/// QR code par l'appareil photo, ou depuis une capture d'écran.
struct ScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var problem: String?
    let found: (String) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if DataScannerViewController.isSupported, DataScannerViewController.isAvailable {
                    Camera(found: found).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                } else {
                    Spacer()
                    Text("L'appareil photo n'est pas disponible. Choisis une capture d'écran du QR code.").multilineTextAlignment(.center)
                    Spacer()
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                PhotosPicker("Depuis une capture d'écran", selection: $photo, matching: .images).buttonStyle(PillButton())
            }
            .padding(18)
            .navigationTitle("Scanner le QR code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .onChange(of: photo) { item in
            guard let item else { return }
            photo = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = CIImage(data: data) else { problem = "Image illisible."; return }
                let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
                let text = detector?.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first { OTP($0) != nil }
                if let text { found(text) } else { problem = "Aucun QR code de double authentification dans cette image." }
            }
        }
    }

    private struct Camera: UIViewControllerRepresentable {
        let found: (String) -> Void

        func makeCoordinator() -> Reader { Reader(found) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) { try? scanner.startScanning() }

        static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Reader) { scanner.stopScanning() }

        @MainActor final class Reader: NSObject, DataScannerViewControllerDelegate {
            let found: (String) -> Void
            private var done = false
            init(_ found: @escaping (String) -> Void) { self.found = found }

            func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
                for case .barcode(let code) in items {
                    guard !done, let text = code.payloadStringValue, OTP(text) != nil else { continue }
                    done = true
                    found(text)
                }
            }
        }
    }
}
