//! Codes à usage unique (RFC 6238) : une clé seule ou un lien otpauth:// complet.
use hmac::{Hmac, Mac};
use serde::Serialize;

#[derive(Serialize, Debug, PartialEq)]
pub struct Code {
    pub code: String,
    pub left: u64,
    pub period: u64,
}

fn base32(text: &str) -> Option<Vec<u8>> {
    let (mut bits, mut count, mut out) = (0u32, 0, Vec::new());
    let letters = text
        .chars()
        .filter(|c| !c.is_whitespace() && *c != '-' && *c != '=');
    for c in letters {
        let value = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".find(c.to_ascii_uppercase())? as u32;
        bits = (bits << 5 | value) & 0xffff;
        count += 5;
        if count >= 8 {
            count -= 8;
            out.push((bits >> count) as u8);
        }
    }
    (out.len() >= 5).then_some(out)
}

pub fn code(secret: &str, now: u64) -> Option<Code> {
    let text = secret.trim();
    let (mut key, mut digits, mut period, mut algorithm) =
        (text.to_owned(), 6u32, 30u64, "SHA1".to_owned());
    if text.to_lowercase().starts_with("otpauth://") {
        let link = url::Url::parse(text).ok()?;
        if !link.host_str()?.eq_ignore_ascii_case("totp") {
            return None;
        }
        key.clear();
        for (name, value) in link.query_pairs() {
            match name.to_lowercase().as_str() {
                "secret" => key = value.into_owned(),
                "digits" => digits = value.parse().unwrap_or(6).clamp(6, 8),
                "period" => period = value.parse().unwrap_or(30).clamp(10, 120),
                "algorithm" => algorithm = value.to_uppercase(),
                _ => {}
            }
        }
    }
    let key = base32(&key)?;
    let counter = (now / period).to_be_bytes();
    macro_rules! mac {
        ($hash:ty) => {{
            let mut mac = Hmac::<$hash>::new_from_slice(&key).ok()?;
            mac.update(&counter);
            mac.finalize().into_bytes().to_vec()
        }};
    }
    let hash = match algorithm.as_str() {
        "SHA256" => mac!(sha2::Sha256),
        "SHA512" => mac!(sha2::Sha512),
        _ => mac!(sha1::Sha1),
    };
    let start = (hash[hash.len() - 1] & 15) as usize;
    let number = u32::from_be_bytes(hash[start..start + 4].try_into().ok()?) & 0x7fff_ffff;
    Some(Code {
        code: format!(
            "{:0width$}",
            number % 10u32.pow(digits),
            width = digits as usize
        ),
        left: period - now % period,
        period,
    })
}

#[cfg(test)]
mod tests {
    use super::code;
    #[test]
    fn official_values() {
        // RFC 6238, annexe B
        let link = |secret: &str, algorithm: &str| {
            format!("otpauth://totp/x?secret={secret}&digits=8&algorithm={algorithm}")
        };
        let sha1 = link("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", "SHA1");
        assert_eq!(code(&sha1, 59).unwrap().code, "94287082");
        assert_eq!(code(&sha1, 1111111109).unwrap().code, "07081804");
        let sha256 = link(
            "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA",
            "SHA256",
        );
        assert_eq!(code(&sha256, 59).unwrap().code, "46119246");
        assert_eq!(
            code("gezd gnbv gy3t qojq gezd gnbv gy3t qojq", 59)
                .unwrap()
                .code,
            "287082"
        );
        assert!(code("pas une clé", 0).is_none());
        assert!(code("", 0).is_none());
    }
}
