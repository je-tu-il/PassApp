import CryptoKit
import Foundation

/// Codes à usage unique (RFC 6238). Accepte une clé seule ou un lien otpauth:// complet.
public struct OTP: Equatable, Sendable {
    public var secret: Data
    public var digits = 6
    public var period = 30
    public var algorithm = "SHA1"
    public var issuer = ""
    public var account = ""
    private var source = ""

    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("otpauth://") {
            guard let parts = URLComponents(string: text), parts.host?.lowercased() == "totp" else { return nil }
            func value(_ name: String) -> String? { parts.queryItems?.first { $0.name.lowercased() == name }?.value }
            guard let key = value("secret"), let data = Self.base32(key) else { return nil }
            secret = data
            digits = min(8, max(6, Int(value("digits") ?? "") ?? 6))
            period = min(120, max(10, Int(value("period") ?? "") ?? 30))
            algorithm = (value("algorithm") ?? "SHA1").uppercased()
            let label = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            issuer = value("issuer") ?? (label.count == 2 ? label[0] : "")
            account = label.last ?? ""
            source = digits == 6 && period == 30 && algorithm == "SHA1" ? key : text
        } else {
            guard let data = Self.base32(text) else { return nil }
            secret = data
            source = text
        }
    }

    /// Ce qu'on garde dans le coffre : la clé seule si tout est standard, sinon le lien entier.
    public var stored: String { source }

    public func code(at date: Date = Date()) -> String {
        var counter = UInt64(max(0, date.timeIntervalSince1970) / Double(period)).bigEndian
        let message = Data(bytes: &counter, count: 8), key = SymmetricKey(data: secret)
        let hash: [UInt8]
        switch algorithm {
        case "SHA256": hash = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case "SHA512": hash = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        default: hash = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        }
        let start = Int(hash[hash.count - 1] & 0x0F)
        let number: UInt32 = hash[start..<start + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) } & 0x7FFF_FFFF
        let limit: UInt32 = digits == 8 ? 100_000_000 : digits == 7 ? 10_000_000 : 1_000_000
        let text = String(number % limit)
        return String(repeating: "0", count: digits - text.count) + text
    }

    public func remaining(at date: Date = Date()) -> Double {
        Double(period) - date.timeIntervalSince1970.truncatingRemainder(dividingBy: Double(period))
    }

    static func base32(_ text: String) -> Data? {
        let letters = text.uppercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "=" }
        guard letters.count >= 8 else { return nil }
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits: UInt32 = 0, count = 0
        var bytes = Data()
        for letter in letters {
            guard let value = alphabet.firstIndex(of: letter) else { return nil }
            bits = (bits << 5 | UInt32(value)) & 0xFFFF
            count += 5
            if count >= 8 {
                count -= 8
                bytes.append(UInt8((bits >> UInt32(count)) & 0xFF))
            }
        }
        return bytes
    }
}

public enum Password {
    /// Aléatoire du système, avec au moins une lettre de chaque sorte.
    public static func strong(length: Int = 20) -> String {
        let groups = ["abcdefghijkmnopqrstuvwxyz", "ABCDEFGHJKLMNPQRSTUVWXYZ", "23456789", "!@#$%&*-_=+?"].map { Array($0) }
        let all = groups.flatMap { $0 }
        var letters = groups.compactMap { $0.randomElement() }
        while letters.count < length { letters.append(all.randomElement()!) }
        return String(letters.shuffled())
    }

    /// Facile à retenir et à taper : quatre mots inventés, environ 73 bits de hasard.
    public static func easy() -> String {
        let first = Array("bdfgjklmnprstv"), second = Array("aeiou")
        return (0..<4).map { _ in
            (0..<3).map { _ in String(first.randomElement()!) + String(second.randomElement()!) }.joined().capitalized
        }.joined(separator: "-")
    }
}
