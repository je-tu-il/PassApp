import Foundation

/// Lit les exports des autres gestionnaires : CSV, JSON et liens otpauth.
enum VaultImporterHelper {
    static func parse(text: String, filename: String = "") -> [VaultEntry] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }

        // 1. JSON
        if let first = trimmed.first, first == "{" || first == "[", let data = trimmed.data(using: .utf8) {
            if let document = try? JSONDecoder().decode(VaultDocument.self, from: data), !document.entries.isEmpty { return document.entries }
            if let direct = try? JSONDecoder().decode([VaultEntry].self, from: data) { return direct }
        }

        // 2. OTPAUTH URIs
        if trimmed.lowercased().contains("otpauth://") {
            let otpEntries = trimmed.components(separatedBy: .whitespacesAndNewlines).compactMap { link -> VaultEntry? in
                guard link.lowercased().hasPrefix("otpauth://"), let code = OTP(link) else { return nil }
                return VaultEntry(title: code.issuer.isEmpty ? "Code à usage unique" : code.issuer, username: code.account, totpSecret: code.stored)
            }
            if !otpEntries.isEmpty { return otpEntries }
        }

        // 3. CSV
        return parseCSV(text: trimmed)
    }

    private static func parseCSV(text: String) -> [VaultEntry] {
        let delimiter: Character = text.contains(";") && !text.contains(",") ? ";" : ","
        var table = rows(text, delimiter: delimiter)
        guard table.count > 1 else { return [] }
        let headers = table.removeFirst().map { $0.lowercased() }

        let titleIdx = headers.firstIndex(where: { $0 == "name" || $0 == "title" || $0 == "site" }) ?? -1
        let urlIdx = headers.firstIndex(where: { $0 == "url" || $0 == "login_uri" || $0 == "website" }) ?? -1
        let userIdx = headers.firstIndex(where: { $0 == "username" || $0 == "login_username" || $0 == "login" || $0 == "identifiant" || $0 == "user" }) ?? -1
        let passIdx = headers.firstIndex(where: { $0 == "password" || $0 == "login_password" || $0 == "mot de passe" || $0 == "pwd" }) ?? -1
        let notesIdx = headers.firstIndex(where: { $0 == "notes" || $0 == "note" || $0 == "commentaire" }) ?? -1
        let totpIdx = headers.firstIndex(where: { $0 == "totp" || $0 == "login_totp" || $0 == "otp" || $0 == "2fa" }) ?? -1

        var result: [VaultEntry] = []
        for cols in table {

            let url = (urlIdx >= 0 && urlIdx < cols.count) ? cols[urlIdx] : ""
            var title = (titleIdx >= 0 && titleIdx < cols.count) ? cols[titleIdx] : ""
            let username = (userIdx >= 0 && userIdx < cols.count) ? cols[userIdx] : ""
            let password = (passIdx >= 0 && passIdx < cols.count) ? cols[passIdx] : ""
            let notes = (notesIdx >= 0 && notesIdx < cols.count) ? cols[notesIdx] : ""
            let totp = (totpIdx >= 0 && totpIdx < cols.count) ? cols[totpIdx] : ""

            if title.isEmpty && !url.isEmpty {
                if let u = URL(string: url), let host = u.host {
                    title = host.replacingOccurrences(of: "www.", with: "")
                } else {
                    title = url
                }
            }
            if title.isEmpty && !username.isEmpty {
                title = username
            }

            if !title.isEmpty || !username.isEmpty || !password.isEmpty {
                result.append(VaultEntry(
                    title: title.isEmpty ? "Identifiant importé" : title,
                    username: username,
                    password: password.isEmpty ? nil : password,
                    url: url.isEmpty ? nil : url,
                    notes: notes.isEmpty ? nil : notes,
                    totpSecret: totp.isEmpty ? nil : totp,
                    category: "Personnel"
                ))
            }
        }
        return result
    }

    /// Lit tout le texte d'un coup : une note entre guillemets peut contenir des retours à la ligne.
    private static func rows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        let letters = Array(text.replacingOccurrences(of: "\r\n", with: "\n") + "\n")
        var index = 0
        while index < letters.count {
            let letter = letters[index]
            if letter == "\"" {
                if quoted, index + 1 < letters.count, letters[index + 1] == "\"" { cell.append("\""); index += 1 } else { quoted.toggle() }
            } else if !quoted, letter == delimiter || letter == "\n" {
                row.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
                if letter == "\n" {
                    if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
                    row = []
                }
            } else {
                cell.append(letter)
            }
            index += 1
        }
        return rows
    }
}
