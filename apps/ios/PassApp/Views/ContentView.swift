import StoreKit
import SwiftUI
import UIKit

private func tr(_ fr: String, _ en: String, lang: String) -> String {
    lang == "en" ? en : fr
}

@MainActor
final class PassAppStore: ObservableObject {
    static let lifetimeID = "com.jetuil.passapp.pro.lifetime"
    static let monthlyID = "com.jetuil.passapp.pro.monthly"

    @Published private(set) var products: [Product] = []
    @Published private(set) var isPro = false
    @Published private(set) var busy = false
    @Published var statusMessage: String?

    private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
        Task { await load() }
    }

    deinit {
        updatesTask?.cancel()
    }

    func product(for id: String) -> Product? {
        products.first { $0.id == id }
    }

    func load() async {
        do {
            let fetched = try await Product.products(for: [Self.lifetimeID, Self.monthlyID])
            products = fetched.sorted { $0.id < $1.id }
        } catch {
            // Products may be unavailable offline or before App Store Connect configuration.
        }
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.revocationDate == nil,
               (transaction.productID == Self.lifetimeID || transaction.productID == Self.monthlyID) {
                unlocked = true
            }
        }
        isPro = unlocked
    }

    func purchase(id: String, lang: String) async {
        guard !busy else { return }
        busy = true
        statusMessage = nil
        defer { busy = false }

        if product(for: id) == nil {
            await load()
        }
        guard let target = product(for: id) else {
            statusMessage = tr(
                "Achats intégrés indisponibles pour le moment. Vérifiez votre connexion App Store.",
                "In-App Purchases are currently unavailable. Please check your App Store connection.",
                lang: lang
            )
            return
        }

        do {
            let result = try await target.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    await refreshEntitlements()
                    statusMessage = tr("Merci ! PassApp Pro est actif.", "Thank you! PassApp Pro is active.", lang: lang)
                case .unverified:
                    statusMessage = tr("Impossible de vérifier l'achat.", "Could not verify the purchase.", lang: lang)
                }
            case .userCancelled:
                break
            case .pending:
                statusMessage = tr("Achat en attente de validation.", "Purchase is pending approval.", lang: lang)
            @unknown default:
                break
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func restore(lang: String) async {
        guard !busy else { return }
        busy = true
        statusMessage = nil
        defer { busy = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = isPro
                ? tr("Achats restaurés. PassApp Pro est actif.", "Purchases restored. PassApp Pro is active.", lang: lang)
                : tr("Aucun achat PassApp Pro trouvé pour ce compte Apple.", "No PassApp Pro purchases found for this Apple Account.", lang: lang)
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

public struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var vault = VaultModel()
    @StateObject private var store = PassAppStore()
    @AppStorage("accentTheme") private var accent = "emerald"

    public init() {}

    public var body: some View {
        Group {
            if !vault.exists { CreateVaultView() } else if vault.locked { LockedView() } else { HomeView() }
        }
        .environmentObject(vault)
        .environmentObject(store)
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
    @AppStorage("appLanguage") private var lang = "fr"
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
                    Text(tr("Un seul mot de passe à retenir", "One master password to remember", lang: lang))
                        .font(.largeTitle.weight(.heavy)).padding(.top, 60)
                    Text(tr(
                        "Il ouvre ton coffre. Personne ne peut le retrouver à ta place, garde-le aussi sur papier.",
                        "It unlocks your local encrypted vault. Nobody can recover it for you—keep a written backup.",
                        lang: lang
                    )).foregroundStyle(.secondary)
                    Button(tr("Proposer un mot de passe fort", "Suggest a strong password", lang: lang)) {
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
                        field(tr("Mot de passe", "Password", lang: lang), $password, 0)
                        Divider().padding(.leading, 18)
                        field(tr("Encore une fois", "Confirm password", lang: lang), $confirmation, 1)
                    }
                    .card()
                    HStack {
                        Button(shown ? tr("Masquer", "Hide", lang: lang) : tr("Afficher", "Show", lang: lang)) { shown.toggle() }
                        Spacer()
                        if !password.isEmpty, !ready {
                            Text(password.count < 12
                                 ? tr("Encore \(12 - password.count) caractères", "\(12 - password.count) more characters", lang: lang)
                                 : tr("Les deux ne correspondent pas", "Passwords do not match", lang: lang))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    if LocalVault.biometrics != .none {
                        let bioName = LocalVault.biometrics == .faceID ? "Face ID" : "Touch ID"
                        Toggle(tr("Ouvrir avec \(bioName)", "Unlock with \(bioName)", lang: lang), isOn: $biometrics).padding(18).card()
                    }
                    if let error = vault.unlockError { Text(error).foregroundStyle(.red) }
                    Button(vault.busy ? tr("Création…", "Creating…", lang: lang) : tr("Créer mon coffre", "Create my vault", lang: lang)) {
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
    @AppStorage("appLanguage") private var lang = "fr"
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
                    let bioName = LocalVault.biometrics == .touchID ? "Touch ID" : "Face ID"
                    Button(tr("Ouvrir avec \(bioName)", "Unlock with \(bioName)", lang: lang)) { vault.unlockWithBiometrics() }.buttonStyle(PillButton())
                }
                SecureField(tr("Mot de passe principal", "Master password", lang: lang), text: $password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(open)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 56)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                if !password.isEmpty { Button(tr("Ouvrir", "Unlock", lang: lang), action: open).buttonStyle(PillButton()) }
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
    @AppStorage("appLanguage") private var lang = "fr"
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

    private func filterLabel(_ key: String) -> String {
        switch key {
        case "Tout": return tr("Tout", "All", lang: lang)
        case "Favoris": return tr("Favoris", "Favorites", lang: lang)
        case "Codes": return tr("Codes", "2FA Codes", lang: lang)
        case "Notes": return "Notes"
        case "Fichiers": return tr("Fichiers", "Files", lang: lang)
        default: return key
        }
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
                .accessibilityLabel(tr("Ajouter", "Add", lang: lang))
                .padding(.bottom, 14)
            }
            .navigationTitle(tr("Coffre", "Vault", lang: lang))
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { vault.lock(byHand: true) } label: { Image(systemName: "lock.fill") }
                        .accessibilityLabel(tr("Verrouiller", "Lock", lang: lang))
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { sheet = .settings } label: { Image(systemName: "gearshape.fill") }
                        .accessibilityLabel(tr("Réglages", "Settings", lang: lang))
                }
            }
            .navigationDestination(for: String.self) { EntryView(id: $0) }
        }
        .overlay(alignment: .top) {
            if let copied = vault.copied {
                Text(tr("\(copied) copié", "\(copied) copied", lang: lang)).font(.subheadline.weight(.semibold)).padding(.horizontal, 18).frame(height: 44)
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
            Text(tr("Ton coffre est prêt", "Your vault is ready", lang: lang)).font(.largeTitle.weight(.heavy))
            Text(tr(
                "Touche + pour ranger un compte, une note ou un fichier. Ou ramène tout depuis ton ancien gestionnaire.",
                "Tap + to save a login, secure note, or file—or import everything from your previous password manager.",
                lang: lang
            )).foregroundStyle(.secondary)
            Button(tr("Importer mes mots de passe", "Import my passwords", lang: lang)) { sheet = .importing }.buttonStyle(PillButton(filled: false))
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
                                    Text(filterLabel(name)).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 40)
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
                if shown.isEmpty { Text(tr("Rien ici.", "Nothing here.", lang: lang)).foregroundStyle(.secondary).padding(.top, 50) }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 110)
        }
        .searchable(text: $search, prompt: tr("Rechercher", "Search", lang: lang))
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
                Button { vault.copy(password, tr("Mot de passe", "Password", lang: lang)) } label: {
                    Image(systemName: "key.fill").frame(width: 46, height: 46).background(.tint.opacity(0.13), in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityLabel(tr("Copier le mot de passe de \(entry.title)", "Copy password for \(entry.title)", lang: lang))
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
        if !entry.attachments.isEmpty { return entry.attachments.count == 1 ? entry.attachments[0].name : "\(entry.attachments.count) " + tr("fichiers", "files", lang: lang) }
        return entry.folder
    }
}

/// Le gros + : ce qu'on veut ranger, avec les bons champs déjà prêts.
private struct AddMenu: View {
    let choose: (Template) -> Void
    let importing: () -> Void
    @AppStorage("appLanguage") private var lang = "fr"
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
                            Text(tr("Services connus", "Popular services", lang: lang)).font(.title3.weight(.bold)).padding(.top, 10)
                        }
                        VStack(spacing: 0) {
                            ForEach(services) { template in
                                Button { choose(template) } label: {
                                    HStack(spacing: 14) {
                                        Badge(title: template.name, size: 38)
                                        Text(template.name).font(.headline)
                                        Spacer()
                                        if template.parts.contains(.otp) { Text(tr("avec code", "with 2FA", lang: lang)).font(.footnote).foregroundStyle(.secondary) }
                                    }
                                    .padding(.horizontal, 14).frame(minHeight: 58).contentShape(Rectangle())
                                }
                            }
                            if services.isEmpty {
                                Button(tr("Créer « \(search) »", "Create \"\(search)\"", lang: lang)) {
                                    choose(Template(name: search, title: false, parts: [.username, .password]))
                                }
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 58)
                            }
                        }
                        .card()
                        Button(tr("Importer d'un autre gestionnaire", "Import from another manager", lang: lang), action: importing).buttonStyle(PillButton(filled: false))
                    }
                    .buttonStyle(.plain)
                    .padding(18)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Apple, Google, ma banque…", "Apple, Google, bank…", lang: lang))
            .navigationTitle(tr("Que veux-tu ranger ?", "What would you like to save?", lang: lang))
            .navigationBarTitleDisplayMode(.inline)
        }
        .fontDesign(.rounded)
    }
}

private struct BackupShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct VaultShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct SettingsView: View {
    @EnvironmentObject private var vault: VaultModel
    @EnvironmentObject private var store: PassAppStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("accentTheme") private var accent = "emerald"
    @AppStorage("appLanguage") private var lang = "fr"
    @State private var backupItem: BackupShareItem?
    @State private var showLegal = false
    let importing: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("Couleur", "Accent Color", lang: lang)) {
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

                Section(tr("Langue", "Language", lang: lang)) {
                    Picker(tr("Langue de l'interface", "App Language", lang: lang), selection: $lang) {
                        Text("Français").tag("fr")
                        Text("English").tag("en")
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    if LocalVault.biometrics != .none {
                        let bioName = LocalVault.biometrics == .faceID ? "Face ID" : "Touch ID"
                        Toggle(tr("Ouvrir avec \(bioName)", "Unlock with \(bioName)", lang: lang),
                               isOn: Binding(get: { vault.biometrics }, set: vault.setBiometrics))
                    }
                    Button {
                        exportEncryptedVault()
                    } label: {
                        Label(tr("Exporter une sauvegarde chiffrée", "Export Encrypted Backup", lang: lang),
                              systemImage: "square.and.arrow.up")
                    }
                    Button {
                        importing()
                    } label: {
                        Label(tr("Importer d'un autre gestionnaire", "Import from another manager", lang: lang),
                              systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text(tr("Coffre et sauvegarde", "Vault & Backup", lang: lang))
                } footer: {
                    Text(tr(
                        "Tout est chiffré en AES-256-GCM sur cet iPhone. Le fichier exporté reste entièrement chiffré par votre mot de passe principal. PassApp se verrouille dès que vous la quittez.",
                        "Everything is encrypted with AES-256-GCM locally on this iPhone. The exported backup stays fully encrypted with your master password. PassApp locks automatically when you leave it.",
                        lang: lang
                    ))
                }

                Section {
                    if store.isPro {
                        Label(tr("PassApp Pro actif — merci pour votre soutien !", "PassApp Pro Active — thank you for your support!", lang: lang),
                              systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.tint)
                    } else {
                        Button {
                            Task { await store.purchase(id: PassAppStore.lifetimeID, lang: lang) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tr("PassApp Pro — À vie", "PassApp Pro — Lifetime", lang: lang)).font(.headline)
                                    Text(tr("Achat unique, sans abonnement", "One-time purchase, no subscription", lang: lang))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(store.product(for: PassAppStore.lifetimeID)?.displayPrice ?? "9,99 €")
                                    .font(.headline).foregroundStyle(.tint)
                            }
                        }
                        .disabled(store.busy)

                        Button {
                            Task { await store.purchase(id: PassAppStore.monthlyID, lang: lang) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tr("PassApp Pro — Mensuel", "PassApp Pro — Monthly", lang: lang)).font(.headline)
                                    Text(tr("Abonnement mensuel résiliable à tout moment", "Monthly subscription, cancel anytime", lang: lang))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text((store.product(for: PassAppStore.monthlyID)?.displayPrice ?? "1,99 €") + tr("/mois", "/mo", lang: lang))
                                    .font(.headline).foregroundStyle(.tint)
                            }
                        }
                        .disabled(store.busy)
                    }

                    Button {
                        Task { await store.restore(lang: lang) }
                    } label: {
                        Label(tr("Restaurer les achats", "Restore Purchases", lang: lang), systemImage: "arrow.clockwise")
                    }
                    .disabled(store.busy)

                    if store.busy {
                        HStack {
                            ProgressView()
                            Text(tr("Connexion à l'App Store…", "Connecting to App Store…", lang: lang))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }

                    if let message = store.statusMessage {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("PassApp Pro")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr(
                            "Le paiement est débité de votre compte Apple lors de la confirmation. L'abonnement mensuel se renouvelle automatiquement sauf résiliation au moins 24 h avant la fin de la période en cours dans les réglages de votre compte App Store.",
                            "Payment is charged to your Apple Account at confirmation of purchase. The monthly subscription renews automatically unless cancelled at least 24 hours before the end of the current period in your App Store Account Settings.",
                            lang: lang
                        ))
                        Button(tr("Politique de confidentialité et conditions d'utilisation", "Privacy Policy & Terms of Use", lang: lang)) {
                            showLegal = true
                        }
                        .font(.footnote)
                    }
                }

                Section(tr("Confidentialité et mentions légales", "Privacy & Legal", lang: lang)) {
                    Button {
                        showLegal = true
                    } label: {
                        Label(tr("Politique de confidentialité et conditions", "Privacy Policy & Terms", lang: lang),
                              systemImage: "hand.raised.fill")
                    }
                    LabeledContent(tr("Version", "Version", lang: lang), value: "1.0.0")
                }
            }
            .navigationTitle(tr("Réglages", "Settings", lang: lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .sheet(item: $backupItem, onDismiss: {
                vault.editing = false
            }) { item in
                VaultShareSheet(items: [item.url])
            }
            .sheet(isPresented: $showLegal) {
                LegalDocumentSheet(lang: lang)
            }
        }
        .fontDesign(.rounded)
    }

    private func exportEncryptedVault() {
        do {
            let url = try LocalVault.createEncryptedBackupCopy()
            vault.editing = true
            backupItem = BackupShareItem(url: url)
        } catch {
            vault.problem = error.localizedDescription
        }
    }
}

private struct LegalDocumentSheet: View {
    let lang: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(tr("Politique de confidentialité", "Privacy Policy", lang: lang))
                        .font(.title2.bold())

                    Text(tr(
                        "PassApp est conçu selon un principe strict de zéro connaissance et de zéro collecte de données. Vos mots de passe, codes 2FA, notes et pièces jointes sont chiffrés localement sur votre appareil à l'aide d'AES-256-GCM et d'une dérivation de clé PBKDF2-HMAC-SHA256 (600 000 itérations).",
                        "PassApp is built around strict zero-knowledge and zero-data-collection principles. Your passwords, 2FA codes, secure notes, and attachments are encrypted locally on your device using AES-256-GCM and PBKDF2-HMAC-SHA256 (600,000 iterations).",
                        lang: lang
                    ))

                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("• Aucune collecte de données personnelles : aucun compte cloud obligatoire, aucune télémétrie, aucun traceur publicitaire.",
                                "• Zero personal data collection: no mandatory cloud account, no analytics, no advertising trackers.", lang: lang))
                        Text(tr("• Biométrie (Face ID / Touch ID) : gérée exclusivement par le Trousseau sécurisé d'iOS sur cet appareil.",
                                "• Biometrics (Face ID / Touch ID): protected exclusively by the local iOS Keychain on this device.", lang: lang))
                        Text(tr("• Appareil photo : utilisé uniquement pour scanner les QR codes d'authentification à deux facteurs (TOTP). Aucune image n'est conservée ni transmise.",
                                "• Camera access: used strictly to scan 2FA (TOTP) QR codes locally. No image is ever saved or transmitted.", lang: lang))
                        Text(tr("• Sauvegardes : lorsque vous exportez une sauvegarde, le fichier partagé reste intégralement chiffré.",
                                "• Backups: when you export a vault backup, the shared file remains fully encrypted.", lang: lang))
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    Divider()

                    Text(tr("Conditions d'utilisation", "Terms of Use", lang: lang))
                        .font(.title2.bold())

                    Text(tr(
                        "PassApp est soumis au contrat de licence d'utilisateur final standard d'Apple (Standard EULA). Vous êtes seul responsable de la conservation de votre mot de passe principal et de vos sauvegardes chiffrées ; aucune récupération serveur n'existe.",
                        "PassApp is licensed under Apple's Standard End User License Agreement (EULA). You are solely responsible for remembering your master password and keeping encrypted backups; no server-side recovery exists.",
                        lang: lang
                    ))

                    Text(tr(
                        "PassApp Pro propose un achat unique à vie (com.jetuil.passapp.pro.lifetime) ainsi qu'un abonnement mensuel à renouvellement automatique (com.jetuil.passapp.pro.monthly). L'abonnement est facturé via votre compte Apple et renouvelé automatiquement sauf annulation au moins 24 heures avant la fin de la période en cours dans les réglages de votre compte Apple.",
                        "PassApp Pro offers a lifetime one-time purchase (com.jetuil.passapp.pro.lifetime) and an auto-renewing monthly subscription (com.jetuil.passapp.pro.monthly). Subscriptions are billed through your Apple Account and automatically renew unless cancelled at least 24 hours before the end of the current billing period in Apple Account Settings.",
                        lang: lang
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    Text("Contact : support@jetuil.app")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
                .padding(20)
            }
            .navigationTitle(tr("Confidentialité & Conditions", "Privacy & Terms", lang: lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Fermer", "Close", lang: lang)) { dismiss() }
                }
            }
        }
        .fontDesign(.rounded)
    }
}
