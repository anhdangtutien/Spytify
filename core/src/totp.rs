use crate::i18n::tr;
use crate::tr_format;
use qrcodegen::{QrCode, QrCodeEcc};
use ring::rand::{SecureRandom, SystemRandom};

const BASE32_ALPHABET: &[u8; 32] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

pub fn sha1_digest(data: &[u8]) -> [u8; 20] {
    let mut h0: u32 = 0x6745_2301;
    let mut h1: u32 = 0xEFCD_AB89;
    let mut h2: u32 = 0x98BA_DCFE;
    let mut h3: u32 = 0x1032_5476;
    let mut h4: u32 = 0xC3D2_E1F0;

    let bit_len = (data.len() as u64).wrapping_mul(8);
    let mut padded = data.to_vec();
    padded.push(0x80);
    while padded.len() % 64 != 56 {
        padded.push(0x00);
    }
    padded.extend_from_slice(&bit_len.to_be_bytes());

    for chunk in padded.chunks_exact(64) {
        let mut w = [0u32; 80];
        for i in 0..16 {
            let j = i * 4;
            w[i] = u32::from_be_bytes([chunk[j], chunk[j + 1], chunk[j + 2], chunk[j + 3]]);
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }

        let (mut a, mut b, mut c, mut d, mut e) = (h0, h1, h2, h3, h4);
        for (i, &wi) in w.iter().enumerate() {
            let (f, k) = match i {
                0..=19 => ((b & c) | ((!b) & d), 0x5A82_7999u32),
                20..=39 => (b ^ c ^ d, 0x6ED9_EBA1u32),
                40..=59 => ((b & c) | (b & d) | (c & d), 0x8F1B_BCDCu32),
                _ => (b ^ c ^ d, 0xCA62_C1D6u32),
            };
            let temp = a
                .rotate_left(5)
                .wrapping_add(f)
                .wrapping_add(e)
                .wrapping_add(k)
                .wrapping_add(wi);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = temp;
        }

        h0 = h0.wrapping_add(a);
        h1 = h1.wrapping_add(b);
        h2 = h2.wrapping_add(c);
        h3 = h3.wrapping_add(d);
        h4 = h4.wrapping_add(e);
    }

    let mut out = [0u8; 20];
    out[0..4].copy_from_slice(&h0.to_be_bytes());
    out[4..8].copy_from_slice(&h1.to_be_bytes());
    out[8..12].copy_from_slice(&h2.to_be_bytes());
    out[12..16].copy_from_slice(&h3.to_be_bytes());
    out[16..20].copy_from_slice(&h4.to_be_bytes());
    out
}

pub fn hmac_sha1(key: &[u8], msg: &[u8]) -> [u8; 20] {
    let mut k_block = [0u8; 64];
    if key.len() > 64 {
        let digest = sha1_digest(key);
        k_block[..20].copy_from_slice(&digest);
    } else {
        k_block[..key.len()].copy_from_slice(key);
    }

    let mut ipad = [0x36u8; 64];
    let mut opad = [0x5Cu8; 64];
    for i in 0..64 {
        ipad[i] ^= k_block[i];
        opad[i] ^= k_block[i];
    }

    let mut inner = Vec::with_capacity(64 + msg.len());
    inner.extend_from_slice(&ipad);
    inner.extend_from_slice(msg);
    let inner_hash = sha1_digest(&inner);

    let mut outer = Vec::with_capacity(64 + 20);
    outer.extend_from_slice(&opad);
    outer.extend_from_slice(&inner_hash);
    sha1_digest(&outer)
}

pub fn base32_encode(bytes: &[u8]) -> String {
    let mut out = String::new();
    let mut buffer: u32 = 0;
    let mut bits_left: u8 = 0;
    for &b in bytes {
        buffer = (buffer << 8) | (b as u32);
        bits_left += 8;
        while bits_left >= 5 {
            bits_left -= 5;
            let idx = ((buffer >> bits_left) & 0x1F) as usize;
            out.push(BASE32_ALPHABET[idx] as char);
        }
    }
    if bits_left > 0 {
        let idx = ((buffer << (5 - bits_left)) & 0x1F) as usize;
        out.push(BASE32_ALPHABET[idx] as char);
    }
    out
}

pub fn base32_decode(secret: &str) -> Result<Vec<u8>, String> {
    let mut out = Vec::new();
    let mut buffer: u32 = 0;
    let mut bits_left: u8 = 0;
    for ch in secret.chars() {
        if ch.is_ascii_whitespace() || ch == '=' || ch == '-' {
            continue;
        }
        let up = ch.to_ascii_uppercase();
        let val = match up {
            'A'..='Z' => (up as u8 - b'A') as u32,
            '2'..='7' => (up as u8 - b'2' + 26) as u32,
            _ => return Err(tr_format!("Ký tự Base32 không hợp lệ: '{ch}'", "Invalid character in the 2FA key: '{ch}'")),
        };
        buffer = (buffer << 5) | val;
        bits_left += 5;
        if bits_left >= 8 {
            bits_left -= 8;
            out.push(((buffer >> bits_left) & 0xFF) as u8);
        }
    }
    if out.is_empty() {
        return Err(tr("Secret 2FA trống.", "The 2FA key is empty.").to_string());
    }
    Ok(out)
}

pub fn generate_totp_secret() -> String {
    let mut bytes = [0u8; 20];
    let rng = SystemRandom::new();
    rng.fill(&mut bytes).expect("OS CSPRNG failed");
    base32_encode(&bytes)
}

fn constant_time_eq(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    if ab.len() != bb.len() {
        return false;
    }
    let mut diff: u8 = 0;
    for (&x, &y) in ab.iter().zip(bb.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

pub fn generate_totp_at_counter(secret_bytes: &[u8], counter: u64) -> String {
    let hmac = hmac_sha1(secret_bytes, &counter.to_be_bytes());
    let offset = (hmac[19] & 0x0F) as usize;
    let bin = ((hmac[offset] as u32 & 0x7F) << 24)
        | ((hmac[offset + 1] as u32) << 16)
        | ((hmac[offset + 2] as u32) << 8)
        | (hmac[offset + 3] as u32);
    format!("{:06}", bin % 1_000_000)
}

pub fn verify_totp_code(secret: &str, code: &str, unix_secs: u64) -> bool {
    let clean_code: String = code.chars().filter(|c| c.is_ascii_digit()).collect();
    if clean_code.len() != 6 {
        return false;
    }
    let Ok(bytes) = base32_decode(secret) else {
        return false;
    };
    let step = unix_secs / 30;
    for delta in [-1i64, 0, 1] {
        let candidate_step = if delta < 0 {
            step.saturating_sub(delta.unsigned_abs())
        } else {
            step.saturating_add(delta as u64)
        };
        if constant_time_eq(&generate_totp_at_counter(&bytes, candidate_step), &clean_code) {
            return true;
        }
    }
    false
}

pub fn build_otpauth_uri(account_label: &str, secret: &str) -> String {
    let label = if account_label.trim().is_empty() {
        "listener"
    } else {
        account_label.trim()
    };
    format!(
        "otpauth://totp/Spytify:{}?secret={}&issuer=Spytify&algorithm=SHA1&digits=6&period=30",
        pct_encode(label),
        secret.trim()
    )
}

/// Mã QR của `text`, tạo ngay trên máy để khóa không đi qua dịch vụ ngoài.
/// Trả về số ô mỗi cạnh và các ô theo từng hàng, 1 là ô đen.
pub fn qr_modules(text: &str) -> Result<(u32, Vec<u8>), String> {
    let qr = QrCode::encode_text(text, QrCodeEcc::Medium).map_err(|_| {
        tr("Không tạo được mã QR.", "Couldn't create the QR code.").to_string()
    })?;
    let size = qr.size();
    let modules = (0..size)
        .flat_map(|y| (0..size).map(move |x| (x, y)))
        .map(|(x, y)| u8::from(qr.get_module(x, y)))
        .collect();
    Ok((size as u32, modules))
}

fn pct_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for b in input.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(*b, b'-' | b'_' | b'.' | b'~') {
            out.push(*b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rfc6238_totp_test_vectors() {
        let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        assert!(verify_totp_code(secret, "287082", 59));
        assert!(verify_totp_code(secret, "287082", 65));
        assert!(!verify_totp_code(secret, "287082", 180));
        assert!(!verify_totp_code(secret, "12345", 59));
    }

    #[test]
    fn generates_valid_32_char_base32_secret_and_otpauth_uri() {
        let sec = generate_totp_secret();
        assert_eq!(sec.len(), 32);
        let raw = base32_decode(&sec).unwrap();
        assert_eq!(raw.len(), 20);
        let uri = build_otpauth_uri("@ferrum", &sec);
        assert!(uri.starts_with("otpauth://totp/Spytify:%40ferrum?secret="));
    }

    #[test]
    fn qr_modules_form_a_square_with_finder_patterns() {
        let uri = build_otpauth_uri("listener@example.com", "GEZDGNBVGY3TQOJQ");
        let (size, modules) = qr_modules(&uri).unwrap();
        let size = size as usize;
        assert_eq!(modules.len(), size * size);
        for (x0, y0) in [(0, 0), (size - 7, 0), (0, size - 7)] {
            for y in 0..7usize {
                for x in 0..7usize {
                    let ring = x.abs_diff(3).max(y.abs_diff(3));
                    assert_eq!(modules[(y0 + y) * size + x0 + x], u8::from(ring != 2));
                }
            }
        }
    }

    #[test]
    fn qr_modules_reject_text_that_does_not_fit() {
        assert!(qr_modules(&"a".repeat(5000)).is_err());
    }
}
