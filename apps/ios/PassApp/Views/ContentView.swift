import SwiftUI

public struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var vault = VaultModel()
    @AppStorage("accentTheme") private var accent = "emerald"

    public init() {}

    public var body: some View {
        Group {
            if !vault.exists { CreateVaultView() } else if vault.locked { LockedView() } else { HomeView() }
        }
        .environmentObject(vault)
        .fontDesign(.rounded)
        .tint((AccentTheme(rawValue: accent) ?? .emerald).color)
        .onChange(of: phase) { vault.phaseChanged($0) }
        .overlay {
            // Rien de lisible dans le sélecteur d'apps
            if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea().accessibilityHidden(true) }
        }
        .alert("PassApp", isPresented: Binding(get: { vault.problem != nil }, set: { if !$0 { vault.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(vault.problem ?? "") }
    }
}

/// Première ouverture : un mot de passe proposé, écrit dans les deux champs d'un coup.
private struct CreateVaultView: View {
    @EnvironmentObject private var vault: VaultModel
    @State private var password = ""
    @State private var confirmation = ""
    @State private var shown = false
    @State private var biometrics = true
    @FocusState private var focus: Int?

    private var ready: Bool { password.count >= 12 && password == confirmation }

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Un seul mot de passe à retenir").font(.largeTitle.weight(.heavy)).padding(.top, 60)
                    Text("Il ouvre ton coffre. Personne ne peut le retrouver à ta place, garde-le aussi sur papier.").foregroundStyle(.secondary)
                    Button("Proposer un mot de passe fort") {
                        let proposal = Password.easy()
                        password = proposal
                        confirmation = proposal
                        shown = true
                        focus = nil
                    }
                    .buttonStyle(PillButton(filled: false))
                    VStack(spacing: 0) {
                        // iOS range l'identifiant et le mot de passe ensemble dans l'app Mots de passe
                        TextField("", text: .constant("PassApp")).textContentType(.username).frame(height: 0).opacity(0).accessibilityHidden(true).disabled(true)
                        field("Mot de passe", $password, 0)
                        Divider().padding(.leading, 18)
                        field("Encore une fois", $confirmation, 1)
                    }
                    .card()
                    HStack {
                        Button(shown ? "Masquer" : "Afficher") { shown.toggle() }
                        Spacer()
                        if !password.isEmpty, !ready {
                            Text(password.count < 12 ? "Encore \(12 - password.count) caractères" : "Les deux ne correspondent pas").foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    if LocalVault.biometrics != .none {
                        Toggle("Ouvrir avec \(LocalVault.biometrics == .faceID ? "Face ID" : "Touch ID")", isOn: $biometrics).padding(18).card()
                    }
                    if let error = vault.unlockError { Text(error).foregroundStyle(.red) }
                    Button(vault.busy ? "Création…" : "Créer mon coffre") {
                        vault.create(password: password, biometrics: biometrics && LocalVault.biometrics != .none)
                    }
                    .buttonStyle(PillButton())
                    .disabled(!ready || vault.busy)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        // Un mot de passe rempli d'un coup (Mots de passe, collage) va aussi dans l'autre champ.
        .onChange(of: password) { [password] new in if new.count > password.count + 4 { confirmation = new } }
        .onChange(of: confirmation) { [confirmation] new in if new.count > confirmation.count + 4, password.isEmpty { password = new } }
    }

    private func field(_ label: String, _ text: Binding<String>, _ index: Int) -> some View {
        Group {
            if shown { TextField(label, text: text).autocorrectionDisabled().textInputAutocapitalization(.never) } else { SecureField(label, text: text) }
        }
        .textContentType(.newPassword)
        .focused($focus, equals: index)
        .submitLabel(index == 0 ? .next : .done)
        .onSubmit { focus = index == 0 ? 1 : nil }
        .padding(.horizontal, 18)
        .frame(minHeight: 58)
    }
}

private struct LockedView: View {
    @EnvironmentObject private var vault: VaultModel
    @Environment(\.scenePhase) private var phase
    @State private var password = ""
    @State private var asked = false

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 18) {
                Spacer()
                Image(systemName: "lock.fill").font(.system(size: 44, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 116, height: 116).background(.tint, in: Circle())
                Text("PassApp").font(.largeTitle.weight(.heavy))
                Spacer()
                if vault.biometrics {
                    Button(LocalVault.biometrics == .touchID ? "Ouvrir avec Touch ID" : "Ouvrir avec Face ID") { vault.unlockWithBiometrics() }.buttonStyle(PillButton())
                }
                SecureField("Mot de passe principal", text: $password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(open)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 56)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                if !password.isEmpty { Button("Ouvrir", action: open).buttonStyle(PillButton()) }
                if vault.busy { ProgressView() }
                if let error = vault.unlockError { Text(error).foregroundStyle(.red).multilineTextAlignment(.center) }
            }
            .padding(22)
            .padding(.bottom, 16)
        }
        .task(id: phase) {
            // Face ID se lance tout seul, une fois
            guard phase == .active, vault.biometrics, !asked, !vault.lockedByHand else { return }
            asked = true
            vault.unlockWithBiometrics()
        }
    }

    private func open() {
        guard !password.isEmpty else { return }
        vault.unlock(password: password)
        password = ""
    }
}

private struct HomeView: View {
    @EnvironmentObject private var vault: VaultModel
    @State private var search = ""
    @State private var filter = "Tout"
    @State private var path: [String] = []
    @State private var sheet: Panel?
    @State private var next: Template?

    enum Panel: Identifiable {
        case add, settings, importing, editor(VaultEntry, Set<Template.Part>)
        var id: String {
            switch self {
            case .add: return "add"
            case .settings: return "settings"
            case .importing: return "importing"
            case .editor(let entry, _): return entry.id
            }
        }
    }

    private var filters: [String] {
        var list = ["Tout"]
        if vault.entries.contains(where: \.favorite) { list.append("Favoris") }
        if vault.entries.contains(where: { $0.totpSecret != nil }) { list.append("Codes") }
        if vault.entries.contains(where: { $0.itemType == "note" }) { list.append("Notes") }
        if vault.entries.contains(where: { !$0.attachments.isEmpty }) { list.append("Fichiers") }
        return list + vault.folders
    }

    private var shown: [VaultEntry] {
        vault.entries.filter { entry in
            switch filter {
            case "Tout": break
            case "Favoris": if !entry.favorite { return false }
            case "Codes": if entry.totpSecret == nil { return false }
            case "Notes": if entry.itemType != "note" { return false }
            case "Fichiers": if entry.attachments.isEmpty { return false }
            default: if entry.folder != filter { return false }
            }
            guard !search.isEmpty else { return true }
            var texts: [String] = [entry.title, entry.username, entry.url ?? "", entry.folder ?? ""]
            if entry.itemType == "note" { texts.append(entry.notes ?? "") }
            texts.append(contentsOf: entry.attachments.map(\.name))
            texts.append(contentsOf: entry.fields.map(\.label))
            return texts.contains { $0.localizedStandardContains(search) }
        }
        .sorted { (one: VaultEntry, two: VaultEntry) -> Bool in
            if one.favorite != two.favorite { return one.favorite }
            return one.title.localizedStandardCompare(two.title) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                Backdrop()
                if vault.entries.isEmpty { empty } else { list }
                Button { sheet = .add } label: {
                    Image(systemName: "plus").font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 72, height: 72).background(.tint, in: Circle())
                        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
                }
                .accessibilityLabel("Ajouter")
                .padding(.bottom, 14)
            }
            .navigationTitle("Coffre")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { vault.lock(byHand: true) } label: { Image(systemName: "lock.fill") }.accessibilityLabel("Verrouiller")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { sheet = .settings } label: { Image(systemName: "gearshape.fill") }.accessibilityLabel("Réglages")
                }
            }
            .navigationDestination(for: String.self) { EntryView(id: $0) }
        }
        .overlay(alignment: .top) {
            if let copied = vault.copied {
                Text("\(copied) copié").font(.subheadline.weight(.semibold)).padding(.horizontal, 18).frame(height: 44)
                    .background(.regularMaterial, in: Capsule()).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(item: $sheet, onDismiss: openNext) { panel in
            switch panel {
            case .add: AddMenu { next = $0; sheet = nil } importing: { importNext = true; sheet = nil }
            case .settings: SettingsView { importNext = true; sheet = nil }
            case .importing: ImportSheetView { vault.add($0) }
            case .editor(let entry, let parts): EntryEditor(entry: entry, parts: parts, isNew: true)
            }
        }
    }

    @State private var importNext = false

    /// La fiche s'ouvre quand le menu est vraiment fermé.
    private func openNext() {
        if let template = next {
            next = nil
            sheet = .editor(template.entry(), template.parts)
        } else if importNext {
            importNext = false
            sheet = .importing
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("Ton coffre est prêt").font(.largeTitle.weight(.heavy))
            Text("Touche + pour ranger un compte, une note ou un fichier. Ou ramène tout depuis ton ancien gestionnaire.").foregroundStyle(.secondary)
            Button("Importer mes mots de passe") { sheet = .importing }.buttonStyle(PillButton(filled: false))
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 22)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if filters.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(filters, id: \.self) { name in
                                Button { withAnimation(.snappy) { filter = name } } label: {
                                    Text(name).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 40)
                                        .foregroundStyle(filter == name ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                        .background { if filter == name { Capsule().fill(.tint) } else { Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)) } }
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(filter == name ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                    .padding(.horizontal, -18)
                    .padding(.bottom, 6)
                }
                ForEach(shown) { row($0) }
                if shown.isEmpty { Text("Rien ici.").foregroundStyle(.secondary).padding(.top, 50) }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 110)
        }
        .searchable(text: $search, prompt: "Rechercher")
        .onChange(of: vault.entries) { _ in if !filters.contains(filter) { filter = "Tout" } }
    }

    private func row(_ entry: VaultEntry) -> some View {
        HStack(spacing: 14) {
            Badge(title: entry.title, type: entry.itemType ?? "login")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(entry.title).font(.headline).lineLimit(1)
                    if entry.favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.tint) }
                }
                if let line = detail(entry) { Text(line).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if let otp = entry.totpSecret.flatMap(OTP.init) {
                OTPView(otp: otp) { vault.copy($0, "Code") }
            } else if let password = entry.password, !password.isEmpty {
                Button { vault.copy(password, "Mot de passe") } label: {
                    Image(systemName: "key.fill").frame(width: 46, height: 46).background(.tint.opacity(0.13), in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityLabel("Copier le mot de passe de \(entry.title)")
            }
        }
        .padding(12)
        .card()
        .contentShape(Rectangle())
        .onTapGesture { path = [entry.id] }
        .accessibilityAddTraits(.isButton)
    }

    private func detail(_ entry: VaultEntry) -> String? {
        if !entry.username.isEmpty { return entry.username }
        if entry.itemType == "note" { return entry.notes?.components(separatedBy: .newlines).first { !$0.isEmpty } }
        if !entry.attachments.isEmpty { return entry.attachments.count == 1 ? entry.attachments[0].name : "\(entry.attachments.count) fichiers" }
        return entry.folder
    }
}

/// Le gros + : ce qu'on veut ranger, avec les bons champs déjà prêts.
private struct AddMenu: View {
    let choose: (Template) -> Void
    let importing: () -> Void
    @State private var search = ""

    private var services: [Template] {
        search.isEmpty ? Template.services : Template.services.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if search.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                                ForEach(Template.basics) { template in
                                    Button { choose(template) } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: template.icon).font(.title3).foregroundStyle(.tint).frame(width: 28)
                                            Text(template.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 14).frame(minHeight: 62).card()
                                    }
                                }
                            }
                            Text("Services connus").font(.title3.weight(.bold)).padding(.top, 10)
                        }
                        VStack(spacing: 0) {
                            ForEach(services) { template in
                                Button { choose(template) } label: {
                                    HStack(spacing: 14) {
                                        Badge(title: template.name, size: 38)
                                        Text(template.name).font(.headline)
                                        Spacer()
                                        if template.parts.contains(.otp) { Text("avec code").font(.footnote).foregroundStyle(.secondary) }
                                    }
                                    .padding(.horizontal, 14).frame(minHeight: 58).contentShape(Rectangle())
                                }
                            }
                            if services.isEmpty {
                                Button("Créer « \(search) »") {
                                    choose(Template(name: search, title: false, parts: [.username, .password]))
                                }
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 58)
                            }
                        }
                        .card()
                        Button("Importer d'un autre gestionnaire", action: importing).buttonStyle(PillButton(filled: false))
                    }
                    .buttonStyle(.plain)
                    .padding(18)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Apple, Google, ma banque…")
            .navigationTitle("Que veux-tu ranger ?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .fontDesign(.rounded)
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var vault: VaultModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("accentTheme") private var accent = "emerald"
    let importing: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Couleur") {
                    HStack {
                        ForEach(AccentTheme.allCases) { theme in
                            Button { accent = theme.rawValue } label: {
                                Circle().fill(theme.color).frame(width: 40, height: 40)
                                    .overlay { if accent == theme.rawValue { Image(systemName: "checkmark").font(.headline).foregroundStyle(.white) } }
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(theme.name)
                        }
                    }
                }
                Section {
                    if LocalVault.biometrics != .none {
                        Toggle("Ouvrir avec \(LocalVault.biometrics == .faceID ? "Face ID" : "Touch ID")", isOn: Binding(get: { vault.biometrics }, set: vault.setBiometrics))
                    }
                    Button("Importer d'un autre gestionnaire", action: importing)
                } footer: {
                    Text("Tout est chiffré sur cet iPhone. PassApp se verrouille dès que tu la quittes.")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .fontDesign(.rounded)
    }
}
