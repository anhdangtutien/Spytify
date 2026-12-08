use uuid::Uuid;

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
            _ => return Err(format!("Ký tự Base32 không hợp lệ: '{ch}'")),
        };
        buffer = (buffer << 5) | val;
        bits_left += 5;
        if bits_left >= 8 {
            bits_left -= 8;
            out.push(((buffer >> bits_left) & 0xFF) as u8);
        }
    }
    if out.is_empty() {
        return Err("Secret 2FA trống.".to_string());
    }
    Ok(out)
}

pub fn generate_totp_secret() -> String {
    let u = Uuid::new_v4();
    base32_encode(&u.as_bytes()[..10])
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

#[allow(dead_code)]
pub fn generate_totp_code(secret: &str, unix_secs: u64) -> Result<String, String> {
    let bytes = base32_decode(secret)?;
    Ok(generate_totp_at_counter(&bytes, unix_secs / 30))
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
        if generate_totp_at_counter(&bytes, candidate_step) == clean_code {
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

pub fn build_qr_image_url(otpauth_uri: &str) -> String {
    format!(
        "https://api.qrserver.com/v1/create-qr-code/?size=180x180&margin=6&data={}",
        pct_encode(otpauth_uri)
    )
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
    fn rfc3174_sha1_test_vector() {
        let hash = sha1_digest(b"abc");
        let hex: String = hash.iter().map(|b| format!("{b:02x}")).collect();
        assert_eq!(hex, "a9993e364706816aba3e25717850c26c9cd0d89d");
    }

    #[test]
    fn rfc6238_totp_test_vectors() {
        // ASCII "12345678901234567890" == Base32 "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ";
        assert_eq!(generate_totp_code(secret, 59).unwrap(), "287082");
        assert_eq!(generate_totp_code(secret, 1_111_111_109).unwrap(), "081804");
        assert!(verify_totp_code(secret, "287082", 59));
        // Drift +/- 30s passes, +/- 90s fails
        assert!(verify_totp_code(secret, "287082", 65));
        assert!(!verify_totp_code(secret, "287082", 180));
        assert!(!verify_totp_code(secret, "12345", 59));
    }

    #[test]
    fn generates_valid_16_char_base32_secret_and_otpauth_uri() {
        let sec = generate_totp_secret();
        assert_eq!(sec.len(), 16);
        assert!(base32_decode(&sec).is_ok());
        let uri = build_otpauth_uri("@ferrum", &sec);
        assert!(uri.starts_with("otpauth://totp/Spytify:%40ferrum?secret="));
        assert!(uri.contains("&issuer=Spytify"));
    }
}
