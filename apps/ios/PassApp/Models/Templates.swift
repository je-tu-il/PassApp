import Foundation

/// Ce que chaque service demande vraiment, pour ne rien oublier.
struct Template: Identifiable {
    var id: String { name }
    let name: String
    var icon = "person.crop.circle.fill"
    var type = "login"
    var url: String?
    var title = true
    var parts: Set<Part> = [.username, .password]
    var fields: [VaultField] = []

    enum Part: String, CaseIterable, Identifiable {
        case username, password, otp, url, files, notes
        var id: String { rawValue }
        var name: String {
            switch self {
            case .username: "Identifiant"
            case .password: "Mot de passe"
            case .otp: "Code à usage unique"
            case .url: "Site web"
            case .files: "Fichiers et photos"
            case .notes: "Note"
            }
        }
        var icon: String {
            switch self {
            case .username: "person"
            case .password: "key"
            case .otp: "timer"
            case .url: "globe"
            case .files: "paperclip"
            case .notes: "text.alignleft"
            }
        }
    }

    func entry() -> VaultEntry {
        VaultEntry(title: title ? "" : name, url: url, itemType: type, fields: fields.map { VaultField($0.label, $0.kind) })
    }

    static let basics: [Template] = [
        Template(name: "Compte"),
        Template(name: "Note", icon: "note.text", type: "note", parts: [.notes]),
        Template(name: "Fichier", icon: "doc.fill", type: "file", parts: [.files]),
        Template(name: "Carte bancaire", icon: "creditcard.fill", type: "card", parts: [], fields: [
            VaultField("Titulaire", .text), VaultField("Numéro", .pin), VaultField("Expiration", .text), VaultField("Cryptogramme", .pin), VaultField("Code secret", .pin)
        ]),
        Template(name: "Wi-Fi", icon: "wifi", type: "wifi", parts: [.password], fields: [VaultField("Nom du réseau", .text)]),
        Template(name: "Identité", icon: "person.text.rectangle.fill", type: "identity", parts: [.files], fields: [
            VaultField("Numéro", .secret), VaultField("Expire le", .text)
        ]),
        Template(name: "Portefeuille crypto", icon: "bitcoinsign.circle.fill", type: "wallet", parts: [], fields: [
            VaultField("Phrase de récupération", .multiline), VaultField("Code PIN", .pin), VaultField("Adresse", .text)
        ]),
        Template(name: "Serveur", icon: "server.rack", type: "server", parts: [.username, .password], fields: [
            VaultField("Adresse", .text), VaultField("Clé SSH", .multiline), VaultField("Phrase de la clé", .secret)
        ])
    ]

    static let services: [Template] = [
        Template(name: "Apple", url: "https://account.apple.com", title: false, fields: [
            VaultField("Clé de récupération", .secret), VaultField("Code de l'iPhone", .pin), VaultField("Téléphone de confiance", .phone)
        ]),
        Template(name: "Google", url: "https://accounts.google.com", title: false, parts: [.username, .password, .otp], fields: [
            VaultField("Codes de secours", .multiline), VaultField("E-mail de récupération", .email)
        ]),
        Template(name: "Microsoft", url: "https://account.microsoft.com", title: false, parts: [.username, .password, .otp], fields: [VaultField("Code de récupération", .secret)]),
        Template(name: "Instagram", url: "https://www.instagram.com", title: false, parts: [.username, .password, .otp], fields: [VaultField("Codes de secours", .multiline)]),
        Template(name: "Discord", url: "https://discord.com", title: false, parts: [.username, .password, .otp], fields: [VaultField("Codes de secours", .multiline)]),
        Template(name: "GitHub", url: "https://github.com", title: false, parts: [.username, .password, .otp], fields: [VaultField("Codes de récupération", .multiline), VaultField("Jeton d'accès", .secret)]),
        Template(name: "Amazon", url: "https://www.amazon.fr", title: false, parts: [.username, .password, .otp]),
        Template(name: "Steam", url: "https://store.steampowered.com", title: false, fields: [VaultField("Code de récupération", .secret)]),
        Template(name: "Netflix", url: "https://www.netflix.com", title: false, fields: [VaultField("Code du profil", .pin)]),
        Template(name: "Banque", icon: "building.columns.fill", parts: [.password], fields: [
            VaultField("Numéro client", .text), VaultField("IBAN", .secret), VaultField("Téléphone du conseiller", .phone)
        ]),
        Template(name: "Opérateur mobile", icon: "simcard.fill", parts: [.username, .password], fields: [VaultField("Code PIN de la SIM", .pin), VaultField("Code PUK", .pin)])
    ]

    /// Les champs qu'on peut ajouter à n'importe quelle fiche.
    static let extras: [VaultField] = [
        VaultField("Clé de récupération", .secret), VaultField("Codes de secours", .multiline), VaultField("Phrase secrète", .multiline),
        VaultField("Code PIN", .pin), VaultField("Question secrète", .text), VaultField("Réponse secrète", .secret),
        VaultField("E-mail", .email), VaultField("Téléphone", .phone), VaultField("Autre mot de passe", .secret), VaultField("Autre champ", .text)
    ]
}
