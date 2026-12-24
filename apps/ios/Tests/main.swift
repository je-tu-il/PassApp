import Foundation

func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok  \(name)" : "NON \(name)")
    if !ok { exit(1) }
}

// Valeurs officielles de la RFC 6238
let key = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
check(OTP(key)?.code(at: Date(timeIntervalSince1970: 59)) == "287082", "code SHA1 à 6 chiffres")
check(OTP("otpauth://totp/A:b?secret=\(key)&digits=8")?.code(at: Date(timeIntervalSince1970: 1_111_111_109)) == "07081804", "code à 8 chiffres")
let sha256 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA"
check(OTP("otpauth://totp/A:b?secret=\(sha256)&digits=8&algorithm=SHA256")?.code(at: Date(timeIntervalSince1970: 59)) == "46119246", "code SHA256")
let link = OTP("otpauth://totp/GitHub:moi%40exemple.fr?secret=JBSWY3DPEHPK3PXP&issuer=GitHub")
check(link?.issuer == "GitHub" && link?.account == "moi@exemple.fr" && link?.stored == "JBSWY3DPEHPK3PXP", "lien otpauth")
check(OTP("pas une clé") == nil && OTP("otpauth://hotp/a?secret=JBSWY3DPEHPK3PXP") == nil, "clés refusées")

let csv = "name,url,username,password,note\nBanque,https://b.fr,moi,\"a,\"\"b\",\"ligne 1\nligne 2\"\n"
let imported = VaultImporterHelper.parse(text: csv)
check(imported.count == 1 && imported[0].password == "a,\"b" && imported[0].notes == "ligne 1\nligne 2", "import CSV sur plusieurs lignes")

let strong = Password.strong()
check(strong.count == 20 && strong.contains(where: \.isNumber) && strong.contains(where: \.isUppercase) && strong.contains(where: \.isLowercase), "mot de passe fort")
check(Password.easy().count == 27, "mot de passe facile")

// Un coffre d'avant cette version doit s'ouvrir
let old = Data(#"[{"id":"1","title":"Ancien","username":"u","category":"Personnel","favorite":false,"updated_at":1}]"#.utf8)
let entries = try JSONDecoder().decode([VaultEntry].self, from: old)
check(entries[0].fields.isEmpty && entries[0].attachments.isEmpty, "ancien coffre lisible")
var entry = Template.services[0].entry()
entry.fields[0].value = "ABCD"
let copy = try JSONDecoder().decode(VaultEntry.self, from: JSONEncoder().encode(entry))
check(copy == entry && copy.title == "Apple" && copy.fields.count == 3, "champs libres enregistrés")
