use crate::models::{HistoryItem, Track, User, UserStats};
use rusqlite::{params, Connection};
use sha2::{Digest, Sha256};
use std::sync::Mutex;
use uuid::Uuid;

pub struct DatabaseManager {
    conn: Mutex<Connection>,
}

impl DatabaseManager {
    pub fn new() -> Result<Self, String> {
        // Safe location outside source folder to prevent tauri dev file-watcher reload loops
        let db_dir = std::env::var("LOCALAPPDATA")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(|_| {
                std::env::var("APPDATA")
                    .map(std::path::PathBuf::from)
                    .unwrap_or_else(|_| std::env::temp_dir())
            })
            .join("Spytify");

        std::fs::create_dir_all(&db_dir).map_err(|e| e.to_string())?;
        let db_path = db_dir.join("spytify.db");

        // Seamless migration from Soundify database if available
        if !db_path.exists() {
            if let Some(parent) = db_dir.parent() {
                let old_db = parent.join("Soundify").join("soundify.db");
                if old_db.exists() {
                    let _ = std::fs::copy(&old_db, &db_path);
                }
            }

        }

        let conn = Connection::open(&db_path).map_err(|e| e.to_string())?;

        // Initialize schema
        conn.execute_batch(
            "
            CREATE TABLE IF NOT EXISTS users (
                id TEXT PRIMARY KEY,
                username TEXT UNIQUE NOT NULL,
                password_hash TEXT NOT NULL,
                salt TEXT NOT NULL,
                display_name TEXT NOT NULL,
                avatar TEXT,
                google_id TEXT UNIQUE,
                email TEXT,
                created_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS user_favorites (
                user_id TEXT NOT NULL,
                track_id TEXT NOT NULL,
                track_json TEXT NOT NULL,
                created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
                PRIMARY KEY (user_id, track_id)
            );

            CREATE TABLE IF NOT EXISTS playback_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id TEXT NOT NULL,
                track_id TEXT NOT NULL,
                track_title TEXT NOT NULL,
                artist TEXT NOT NULL,
                source TEXT NOT NULL,
                duration_secs INTEGER NOT NULL,
                listened_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS chat_images (
                id TEXT PRIMARY KEY,
                url_or_key TEXT NOT NULL,
                base64_data TEXT NOT NULL,
                created_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS server_chat_messages (
                id TEXT PRIMARY KEY,
                server_id TEXT NOT NULL,
                channel_id TEXT NOT NULL,
                created_order INTEGER NOT NULL,
                message_json TEXT NOT NULL,
                saved_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX IF NOT EXISTS idx_server_chat_messages_order
                ON server_chat_messages(server_id, created_order DESC, id DESC);

            CREATE TABLE IF NOT EXISTS dm_messages (
                id TEXT PRIMARY KEY,
                room_id TEXT NOT NULL,
                created_order INTEGER NOT NULL,
                message_json TEXT NOT NULL,
                saved_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX IF NOT EXISTS idx_dm_messages_room_order
                ON dm_messages(room_id, created_order DESC, id DESC);

            CREATE TABLE IF NOT EXISTS community_kv (
                scope TEXT NOT NULL,
                key TEXT NOT NULL,
                value_json TEXT NOT NULL,
                updated_at INTEGER NOT NULL,
                PRIMARY KEY (scope, key)
            );
            CREATE INDEX IF NOT EXISTS idx_community_kv_scope
                ON community_kv(scope, updated_at DESC);

            CREATE TABLE IF NOT EXISTS media_cache (
                cache_key TEXT PRIMARY KEY,
                kind TEXT NOT NULL,
                data_url TEXT NOT NULL,
                byte_size INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_media_cache_kind_updated
                ON media_cache(kind, updated_at DESC);
            ",
        )
        .map_err(|e| e.to_string())?;

        // Soft migrations if columns do not exist
        let _ = conn.execute("ALTER TABLE users ADD COLUMN google_id TEXT", []);
        let _ = conn.execute("ALTER TABLE users ADD COLUMN email TEXT", []);
        let _ = conn.execute("ALTER TABLE users ADD COLUMN two_factor_secret TEXT", []);
        let _ = conn.execute("ALTER TABLE users ADD COLUMN two_factor_enabled INTEGER DEFAULT 0", []);
        let _ = conn.execute("ALTER TABLE users ADD COLUMN two_factor_scope TEXT DEFAULT 'both'", []);
        let _ = conn.execute("ALTER TABLE users ADD COLUMN password_cipher TEXT", []);
        let _ = conn.execute("ALTER TABLE playback_history ADD COLUMN path_or_url TEXT", []);
        let _ = conn.execute("ALTER TABLE playback_history ADD COLUMN track_json TEXT", []);

        // Automatic migration: Convert any legacy random UUID user IDs to deterministic user IDs
        // so that accounts seamlessly match across all devices and Google login
        if let Ok(mut stmt) = conn.prepare("SELECT id, username, email FROM users") {
            let legacy_users: Vec<(String, String, Option<String>)> = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, Option<String>>(2)?,
                    ))
                })
                .ok()
                .map(|rows| rows.filter_map(Result::ok).collect())
                .unwrap_or_default();

            for (old_id, username, email) in legacy_users {
                if !old_id.starts_with("usr_") {
                    let seed = email.as_deref().unwrap_or(&username);
                    let new_id = Self::generate_deterministic_user_id(seed);
                    if new_id != old_id {
                        let exists: bool = conn
                            .query_row(
                                "SELECT 1 FROM users WHERE id = ?1",
                                params![new_id],
                                |_| Ok(true),
                            )
                            .unwrap_or(false);

                        if exists {
                            let _ = conn.execute(
                                "UPDATE OR IGNORE user_favorites SET user_id = ?1 WHERE user_id = ?2",
                                params![new_id, old_id],
                            );
                            let _ = conn.execute(
                                "DELETE FROM user_favorites WHERE user_id = ?1",
                                params![old_id],
                            );
                            let _ = conn.execute(
                                "UPDATE playback_history SET user_id = ?1 WHERE user_id = ?2",
                                params![new_id, old_id],
                            );
                            let _ = conn.execute("DELETE FROM users WHERE id = ?1", params![old_id]);
                        } else {
                            let _ = conn.execute(
                                "UPDATE users SET id = ?1 WHERE id = ?2",
                                params![new_id, old_id],
                            );
                            let _ = conn.execute(
                                "UPDATE user_favorites SET user_id = ?1 WHERE user_id = ?2",
                                params![new_id, old_id],
                            );
                            let _ = conn.execute(
                                "UPDATE playback_history SET user_id = ?1 WHERE user_id = ?2",
                                params![new_id, old_id],
                            );
                        }
                    }
                }
            }
        }

        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    pub fn hash_password(password: &str, salt: &str) -> String {
        let mut hasher = Sha256::new();
        hasher.update(password.as_bytes());
        hasher.update(salt.as_bytes());
        format!("{:x}", hasher.finalize())
    }

    /// Deterministic symmetric obfuscation keyed with user_id + salt ("v1:" + hex)
    /// so signed-in Google-verified users can view or recover their password on this device & cloud.
    pub fn encrypt_password_for_user(user_id: &str, salt: &str, plain: &str) -> String {
        let bytes = plain.as_bytes();
        let mut out_hex = String::with_capacity(bytes.len() * 2 + 3);
        out_hex.push_str("v1:");
        for (idx, b) in bytes.iter().enumerate() {
            let block_idx = idx / 32;
            let mut hasher = Sha256::new();
            hasher.update(format!("spytify_pwd_v1:{}:{}:{}", user_id, salt, block_idx).as_bytes());
            let key_block = hasher.finalize();
            let enc = b ^ key_block[idx % 32];
            out_hex.push_str(&format!("{:02x}", enc));
        }
        out_hex
    }

    pub fn decrypt_password_for_user(user_id: &str, salt: &str, cipher: &str) -> Option<String> {
        let hex_part = cipher.strip_prefix("v1:")?;
        if hex_part.is_empty() || hex_part.len() % 2 != 0 {
            return None;
        }
        let mut plain_bytes = Vec::with_capacity(hex_part.len() / 2);
        for (idx, chunk) in hex_part.as_bytes().chunks(2).enumerate() {
            let pair = std::str::from_utf8(chunk).ok()?;
            let enc = u8::from_str_radix(pair, 16).ok()?;
            let block_idx = idx / 32;
            let mut hasher = Sha256::new();
            hasher.update(format!("spytify_pwd_v1:{}:{}:{}", user_id, salt, block_idx).as_bytes());
            let key_block = hasher.finalize();
            plain_bytes.push(enc ^ key_block[idx % 32]);
        }
        String::from_utf8(plain_bytes).ok()
    }

    pub fn generate_deterministic_user_id(identifier: &str) -> String {
        let clean = identifier.trim().to_lowercase();
        let mut hasher = Sha256::new();
        hasher.update(b"spytify_user_id_v2:");
        hasher.update(clean.as_bytes());
        let hex = format!("{:x}", hasher.finalize());
        format!("usr_{}", &hex[..18])
    }

    pub fn register(
        &self,
        username: &str,
        email: Option<&str>,
        password: &str,
        display_name: &str,
    ) -> Result<User, String> {
        let username_clean = username.trim().to_lowercase();
        if username_clean.len() < 3 {
            return Err("Tên tài khoản phải từ 3 ký tự trở lên".to_string());
        }
        if password.len() < 6 {
            return Err("Mật khẩu phải từ 6 ký tự trở lên".to_string());
        }

        let email_clean = email.map(|e| e.trim().to_lowercase()).filter(|e| !e.is_empty());

        let salt = Uuid::new_v4().to_string();
        let password_hash = Self::hash_password(password, &salt);
        
        // Unified deterministic user ID based on email (or username) so it matches across all devices & Google login
        let seed = email_clean.as_deref().unwrap_or(&username_clean);
        let user_id = Self::generate_deterministic_user_id(seed);
        let password_cipher = Self::encrypt_password_for_user(&user_id, &salt, password);

        let disp_name = if display_name.trim().is_empty() {
            username.trim()
        } else {
            display_name.trim()
        };

        let conn = self.conn.lock().map_err(|e| e.to_string())?;

        conn.execute(
            "INSERT INTO users (id, username, email, password_hash, salt, display_name, password_cipher) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![user_id, username_clean, email_clean, password_hash, salt, disp_name, password_cipher],
        )
        .map_err(|e| {
            if e.to_string().contains("UNIQUE constraint failed: users.username") {
                "Tên tài khoản này đã được sử dụng".to_string()
            } else if e.to_string().contains("UNIQUE constraint failed: users.email") {
                "Email này đã được đăng ký tài khoản khác".to_string()
            } else if e.to_string().contains("UNIQUE constraint failed: users.id") {
                "Tài khoản hoặc email này đã tồn tại trên thiết bị".to_string()
            } else {
                e.to_string()
            }
        })?;

        Ok(User {
            id: user_id,
            username: username_clean,
            display_name: disp_name.to_string(),
            avatar: None,
            created_at: "Vừa xong".to_string(),
            email: email_clean,
            two_factor_enabled: Some(false),
            two_factor_secret: None,
            two_factor_scope: Some("both".to_string()),
        })
    }

    pub fn login(&self, identifier: &str, password: &str) -> Result<User, String> {
        let clean_id = identifier.trim().to_lowercase();
        let conn = self.conn.lock().map_err(|e| e.to_string())?;

        // Support login by either username OR email!
        let mut stmt = conn
            .prepare("SELECT id, username, password_hash, salt, display_name, avatar, created_at, email, two_factor_enabled, two_factor_secret, two_factor_scope FROM users WHERE username = ?1 OR email = ?1")
            .map_err(|e| e.to_string())?;

        let user_row = stmt
            .query_row(params![clean_id], |row| {
                let two_factor_int: Option<i32> = row.get(8)?;
                let scope: Option<String> = row.get(10).ok().flatten();
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, String>(6)?,
                    row.get::<_, Option<String>>(7)?,
                    two_factor_int.map(|v| v == 1).unwrap_or(false),
                    row.get::<_, Option<String>>(9)?,
                    scope.unwrap_or_else(|| "both".to_string()),
                ))
            })
            .map_err(|_| "Tài khoản / Email hoặc mật khẩu không chính xác".to_string())?;

        let (id, uname, stored_hash, salt, display_name, avatar, created_at, email, two_factor_enabled, two_factor_secret, two_factor_scope) = user_row;
        let input_hash = Self::hash_password(password, &salt);

        if input_hash != stored_hash {
            return Err("Tài khoản / Email hoặc mật khẩu không chính xác".to_string());
        }

        // Backfill recoverable password cipher on login so user can view it in Profile Security
        let cipher = Self::encrypt_password_for_user(&id, &salt, password);
        let _ = conn.execute(
            "UPDATE users SET password_cipher = ?1 WHERE id = ?2",
            params![cipher, id],
        );

        Ok(User {
            id,
            username: uname,
            display_name,
            avatar,
            created_at,
            email,
            two_factor_enabled: Some(two_factor_enabled),
            two_factor_secret,
            two_factor_scope: Some(two_factor_scope),
        })
    }

    pub fn google_login(
        &self,
        google_id: &str,
        email: &str,
        display_name: &str,
        avatar: Option<&str>,
    ) -> Result<User, String> {
        let clean_email = email.trim().to_lowercase();
        let conn = self.conn.lock().map_err(|e| e.to_string())?;

        // 1. Check if user exists by google_id or email
        let mut stmt = conn
            .prepare("SELECT id, username, display_name, avatar, created_at, email, two_factor_enabled, two_factor_secret, two_factor_scope FROM users WHERE google_id = ?1 OR email = ?2")
            .map_err(|e| e.to_string())?;

        let existing = stmt.query_row(params![google_id, clean_email], |row| {
            let two_factor_int: Option<i32> = row.get(6)?;
            let scope: Option<String> = row.get(8).ok().flatten();
            Ok(User {
                id: row.get(0)?,
                username: row.get(1)?,
                display_name: row.get(2)?,
                avatar: row.get(3)?,
                created_at: row.get(4)?,
                email: row.get(5)?,
                two_factor_enabled: Some(two_factor_int.map(|v| v == 1).unwrap_or(false)),
                two_factor_secret: row.get(7)?,
                two_factor_scope: Some(scope.unwrap_or_else(|| "both".to_string())),
            })
        });

        match existing {
            Ok(mut user) => {
                // Link google_id and refresh Google avatar unless user explicitly uploaded a custom data:image/ avatar
                let incoming_avatar = avatar.map(|s| s.trim()).filter(|s| !s.is_empty());
                let keep_custom = user
                    .avatar
                    .as_deref()
                    .map(|a| a.trim().starts_with("data:image/"))
                    .unwrap_or(false);
                let final_avatar = if keep_custom {
                    user.avatar.as_deref()
                } else {
                    incoming_avatar.or(user.avatar.as_deref())
                };
                let _ = conn.execute(
                    "UPDATE users SET google_id = ?1, avatar = ?2 WHERE id = ?3",
                    params![google_id, final_avatar, user.id],
                );
                user.avatar = final_avatar.map(|s| s.to_string());
                Ok(user)
            }
            Err(rusqlite::Error::QueryReturnedNoRows) => {
                // 2. Create new user with deterministic user_id based on email so it seamlessly matches other devices!
                let user_id = Self::generate_deterministic_user_id(&clean_email);
                let username = clean_email
                    .split('@')
                    .next()
                    .unwrap_or("google_user")
                    .to_lowercase();

                let salt = "GOOGLE_OAUTH";
                let hash = "GOOGLE_OAUTH";
                let clean_avatar = avatar.map(|s| s.trim()).filter(|s| !s.is_empty());

                conn.execute(
                    "INSERT INTO users (id, username, password_hash, salt, display_name, avatar, google_id, email)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                     ON CONFLICT(id) DO UPDATE SET
                        google_id = excluded.google_id,
                        avatar = CASE
                            WHEN users.avatar LIKE 'data:image/%' THEN users.avatar
                            ELSE COALESCE(NULLIF(TRIM(excluded.avatar), ''), NULLIF(TRIM(users.avatar), ''))
                        END",
                    params![user_id, username, hash, salt, display_name, clean_avatar, google_id, clean_email],
                )
                .map_err(|e| e.to_string())?;

                Ok(User {
                    id: user_id,
                    username,
                    display_name: display_name.to_string(),
                    avatar: clean_avatar.map(|s| s.to_string()),
                    created_at: "Vừa xong".to_string(),
                    email: Some(clean_email),
                    two_factor_enabled: Some(false),
                    two_factor_secret: None,
                    two_factor_scope: Some("both".to_string()),
                })
            }
            Err(e) => Err(e.to_string()),
        }
    }

    pub fn import_user(
        &self,
        id: &str,
        username: &str,
        email: Option<&str>,
        password_hash: &str,
        salt: &str,
        display_name: &str,
        avatar: Option<&str>,
        password_cipher: Option<&str>,
    ) -> Result<User, String> {
        let clean_avatar = avatar.map(|s| s.trim()).filter(|s| !s.is_empty());
        {
            let conn = self.conn.lock().map_err(|e| e.to_string())?;

            // Purge any stale local account with conflicting username or email but different id
            // to prevent UNIQUE constraint failure when importing from cloud
            let _ = conn.execute(
                "DELETE FROM users WHERE (LOWER(username) = LOWER(?1) OR (email IS NOT NULL AND LOWER(email) = LOWER(?2))) AND id != ?3",
                params![username, email.unwrap_or(""), id],
            );

            conn.execute(
                "INSERT INTO users (id, username, email, password_hash, salt, display_name, avatar, password_cipher)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                 ON CONFLICT(id) DO UPDATE SET
                    username = excluded.username,
                    email = excluded.email,
                    password_hash = excluded.password_hash,
                    salt = excluded.salt,
                    display_name = excluded.display_name,
                    avatar = CASE
                        WHEN users.avatar LIKE 'data:image/%' THEN users.avatar
                        ELSE COALESCE(NULLIF(TRIM(excluded.avatar), ''), NULLIF(TRIM(users.avatar), ''))
                    END,
                    password_cipher = COALESCE(excluded.password_cipher, users.password_cipher)",
                params![id, username, email, password_hash, salt, display_name, clean_avatar, password_cipher],
            )
            .map_err(|e| e.to_string())?;
        }

        if let Some(stored) = self.get_user_by_id(id)? {
            return Ok(stored);
        }

        Ok(User {
            id: id.to_string(),
            username: username.to_string(),
            display_name: display_name.to_string(),
            avatar: clean_avatar.map(|s| s.to_string()),
            created_at: "Đồng bộ từ Cloud".to_string(),
            email: email.map(|s| s.to_string()),
            two_factor_enabled: Some(false),
            two_factor_secret: None,
            two_factor_scope: Some("both".to_string()),
        })
    }

    pub fn get_user_credentials(&self, user_id: &str) -> Option<(String, String)> {
        let conn = self.conn.lock().ok()?;
        let mut stmt = conn.prepare("SELECT password_hash, salt FROM users WHERE id = ?1").ok()?;
        stmt.query_row(params![user_id], |row| {
            Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
        }).ok()
    }

    pub fn get_user_by_id(&self, user_id: &str) -> Result<Option<User>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT id, username, display_name, avatar, created_at, email, two_factor_enabled, two_factor_secret, two_factor_scope FROM users WHERE id = ?1")
            .map_err(|e| e.to_string())?;

        let res = stmt.query_row(params![user_id], |row| {
            let two_factor_int: Option<i32> = row.get(6)?;
            let scope: Option<String> = row.get(8).ok().flatten();
            Ok(User {
                id: row.get(0)?,
                username: row.get(1)?,
                display_name: row.get(2)?,
                avatar: row.get(3)?,
                created_at: row.get(4)?,
                email: row.get(5)?,
                two_factor_enabled: Some(two_factor_int.map(|v| v == 1).unwrap_or(false)),
                two_factor_secret: row.get(7)?,
                two_factor_scope: Some(scope.unwrap_or_else(|| "both".to_string())),
            })
        });

        match res {
            Ok(u) => Ok(Some(u)),
            Err(rusqlite::Error::QueryReturnedNoRows) => Ok(None),
            Err(e) => Err(e.to_string()),
        }
    }

    pub fn get_all_local_users(&self) -> Result<Vec<User>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT id, username, display_name, avatar, created_at, email, two_factor_enabled, two_factor_secret, two_factor_scope FROM users ORDER BY created_at DESC")
            .map_err(|e| e.to_string())?;

        let user_iter = stmt
            .query_map([], |row| {
                let two_factor_int: Option<i32> = row.get(6)?;
                let scope: Option<String> = row.get(8).ok().flatten();
                Ok(User {
                    id: row.get(0)?,
                    username: row.get(1)?,
                    display_name: row.get(2)?,
                    avatar: row.get(3)?,
                    created_at: row.get(4)?,
                    email: row.get(5)?,
                    two_factor_enabled: Some(two_factor_int.map(|v| v == 1).unwrap_or(false)),
                    two_factor_secret: row.get(7)?,
                    two_factor_scope: Some(scope.unwrap_or_else(|| "both".to_string())),
                })
            })
            .map_err(|e| e.to_string())?;

        let mut users = Vec::new();
        for u in user_iter {
            if let Ok(user) = u {
                users.push(user);
            }
        }
        Ok(users)
    }

    pub fn set_two_factor(&self, user_id: &str, secret: &str, enabled: bool, scope: Option<&str>) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let enabled_int = if enabled { 1 } else { 0 };
        let scope_str = scope.unwrap_or("both");
        conn.execute(
            "UPDATE users SET two_factor_secret = ?1, two_factor_enabled = ?2, two_factor_scope = ?3 WHERE id = ?4",
            params![secret, enabled_int, scope_str, user_id],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn set_two_factor_scope(&self, user_id: &str, scope: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute(
            "UPDATE users SET two_factor_scope = ?1 WHERE id = ?2",
            params![scope, user_id],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn get_user_2fa(&self, user_id: &str) -> Result<(bool, Option<String>, Option<String>), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT two_factor_enabled, two_factor_secret, two_factor_scope FROM users WHERE id = ?1")
            .map_err(|e| e.to_string())?;
        let res = stmt.query_row(params![user_id], |row| {
            let enabled: Option<i32> = row.get(0)?;
            let secret: Option<String> = row.get(1)?;
            let scope: Option<String> = row.get(2).ok().flatten();
            Ok((enabled.unwrap_or(0) == 1, secret, scope))
        });
        match res {
            Ok(v) => Ok(v),
            Err(rusqlite::Error::QueryReturnedNoRows) => Ok((false, None, None)),
            Err(e) => Err(e.to_string()),
        }
    }

    pub fn get_user_2fa_by_identifier(&self, identifier: &str) -> Result<Option<(String, String, bool, Option<String>)>, String> {
        let clean_id = identifier.trim().to_lowercase();
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT id, username, two_factor_enabled, two_factor_secret FROM users WHERE LOWER(username) = ?1 OR LOWER(email) = ?1")
            .map_err(|e| e.to_string())?;
        let res = stmt.query_row(params![clean_id], |row| {
            let id: String = row.get(0)?;
            let uname: String = row.get(1)?;
            let enabled: Option<i32> = row.get(2)?;
            let secret: Option<String> = row.get(3)?;
            Ok((id, uname, enabled.unwrap_or(0) == 1, secret))
        });
        match res {
            Ok(v) => Ok(Some(v)),
            Err(rusqlite::Error::QueryReturnedNoRows) => Ok(None),
            Err(e) => Err(e.to_string()),
        }
    }

    pub fn update_avatar(&self, user_id: &str, avatar: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute(
            "UPDATE users SET avatar = ?1 WHERE id = ?2",
            rusqlite::params![avatar, user_id],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn update_password(&self, user_id: &str, new_password_plain: &str) -> Result<(String, String), String> {
        if new_password_plain.len() < 6 {
            return Err("Mật khẩu mới phải từ 6 ký tự trở lên".to_string());
        }
        let salt = Uuid::new_v4().to_string();
        let password_hash = Self::hash_password(new_password_plain, &salt);
        let password_cipher = Self::encrypt_password_for_user(user_id, &salt, new_password_plain);
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute(
            "UPDATE users SET password_hash = ?1, salt = ?2, password_cipher = ?3 WHERE id = ?4",
            rusqlite::params![password_hash, salt, password_cipher, user_id],
        )
        .map_err(|e| e.to_string())?;
        Ok((password_hash, salt))
    }

    pub fn get_recoverable_password(&self, user_id: &str) -> Option<String> {
        let conn = self.conn.lock().ok()?;
        let mut stmt = conn
            .prepare("SELECT salt, password_cipher FROM users WHERE id = ?1")
            .ok()?;
        let row = stmt
            .query_row(params![user_id], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, Option<String>>(1)?))
            })
            .ok()?;
        let (salt, cipher_opt) = row;
        let cipher = cipher_opt?;
        Self::decrypt_password_for_user(user_id, &salt, &cipher)
    }

    pub fn setup_username_and_password(
        &self,
        user_id: &str,
        new_username: &str,
        new_password_plain: &str,
    ) -> Result<(User, String, String, String), String> {
        let clean_username = new_username.trim().trim_start_matches('@').to_lowercase();
        if clean_username.len() < 3 || clean_username.len() > 24 {
            return Err("Username phải từ 3–24 ký tự".to_string());
        }
        if !clean_username
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '.' || c == '-')
        {
            return Err("Username chỉ được chứa chữ thường, số, dấu chấm, gạch ngang hoặc gạch dưới".to_string());
        }
        if new_password_plain.len() < 6 {
            return Err("Mật khẩu phải từ 6 ký tự trở lên".to_string());
        }

        let salt = Uuid::new_v4().to_string();
        let password_hash = Self::hash_password(new_password_plain, &salt);
        let password_cipher = Self::encrypt_password_for_user(user_id, &salt, new_password_plain);

        {
            let conn = self.conn.lock().map_err(|e| e.to_string())?;
            let _ = conn.execute(
                "DELETE FROM users WHERE LOWER(username) = LOWER(?1) AND id != ?2 AND password_hash IN ('GOOGLE_OAUTH', 'GOOGLE_AUTO_KEY')",
                params![clean_username, user_id],
            );

            let taken: bool = conn
                .query_row(
                    "SELECT COUNT(*) FROM users WHERE LOWER(username) = LOWER(?1) AND id != ?2",
                    params![clean_username, user_id],
                    |row| row.get::<_, i64>(0),
                )
                .map(|c| c > 0)
                .unwrap_or(false);

            if taken {
                return Err("Username đã tồn tại trên thiết bị này. Vui lòng chọn tên khác.".to_string());
            }

            conn.execute(
                "UPDATE users SET username = ?1, password_hash = ?2, salt = ?3, password_cipher = ?4 WHERE id = ?5",
                params![clean_username, password_hash, salt, password_cipher, user_id],
            )
            .map_err(|e| e.to_string())?;
        }

        let user = self
            .get_user_by_id(user_id)?
            .ok_or_else(|| "Không tìm thấy tài khoản sau khi cập nhật".to_string())?;

        Ok((user, password_hash, salt, password_cipher))
    }

    pub fn link_google_to_user(
        &self,
        user_id: &str,
        google_id: &str,
        email: &str,
        avatar: Option<&str>,
    ) -> Result<User, String> {
        let clean_email = email.trim().to_lowercase();
        {
            let conn = self.conn.lock().map_err(|e| e.to_string())?;
            let _ = conn.execute(
                "DELETE FROM users WHERE LOWER(email) = LOWER(?1) AND id != ?2 AND password_hash IN ('GOOGLE_OAUTH', 'GOOGLE_AUTO_KEY')",
                params![clean_email, user_id],
            );
            conn.execute(
                "UPDATE users SET google_id = ?1, email = ?2, avatar = CASE WHEN users.avatar LIKE 'data:image/%' THEN users.avatar ELSE COALESCE(NULLIF(TRIM(?3), ''), NULLIF(TRIM(users.avatar), '')) END WHERE id = ?4",
                params![google_id, clean_email, avatar, user_id],
            )
            .map_err(|e| e.to_string())?;
        }
        self.get_user_by_id(user_id)?
            .ok_or_else(|| "Không tìm thấy tài khoản sau khi liên kết Google".to_string())
    }

    pub fn get_favorites(&self, user_id: &str) -> Result<Vec<Track>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT track_json FROM user_favorites WHERE user_id = ?1 ORDER BY created_at DESC")
            .map_err(|e| e.to_string())?;

        let rows = stmt
            .query_map(params![user_id], |row| row.get::<_, String>(0))
            .map_err(|e| e.to_string())?;

        let mut tracks = Vec::new();
        for r in rows.flatten() {
            if let Ok(track) = serde_json::from_str::<Track>(&r) {
                tracks.push(track);
            }
        }
        Ok(tracks)
    }

    pub fn toggle_favorite(&self, user_id: &str, track: &Track) -> Result<bool, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        
        let exists: bool = conn
            .query_row(
                "SELECT COUNT(*) FROM user_favorites WHERE user_id = ?1 AND track_id = ?2",
                params![user_id, track.id],
                |row| row.get::<_, i64>(0),
            )
            .map(|c| c > 0)
            .unwrap_or(false);

        if exists {
            conn.execute(
                "DELETE FROM user_favorites WHERE user_id = ?1 AND track_id = ?2",
                params![user_id, track.id],
            )
            .map_err(|e| e.to_string())?;
            Ok(false) // Unfavorited
        } else {
            let json = serde_json::to_string(track).map_err(|e| e.to_string())?;
            conn.execute(
                "INSERT INTO user_favorites (user_id, track_id, track_json) VALUES (?1, ?2, ?3)",
                params![user_id, track.id, json],
            )
            .map_err(|e| e.to_string())?;
            Ok(true) // Favorited
        }
    }

    pub fn add_favorite_if_missing(&self, user_id: &str, track: &Track) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let json = serde_json::to_string(track).map_err(|e| e.to_string())?;
        conn.execute(
            "INSERT OR IGNORE INTO user_favorites (user_id, track_id, track_json) VALUES (?1, ?2, ?3)",
            params![user_id, track.id, json],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn add_history(&self, user_id: &str, track: &Track) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let source_str = format!("{:?}", track.source).to_lowercase();
        let track_json = serde_json::to_string(track).unwrap_or_default();
        conn.execute(
            "INSERT INTO playback_history (user_id, track_id, track_title, artist, source, duration_secs, path_or_url, track_json) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            params![user_id, track.id, track.title, track.artist, source_str, track.duration_secs, track.path_or_url, track_json],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn get_history(&self, user_id: &str, limit: u32) -> Result<Vec<HistoryItem>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT id, user_id, track_id, track_title, artist, source, duration_secs, listened_at, path_or_url, track_json FROM playback_history WHERE user_id = ?1 ORDER BY listened_at DESC LIMIT ?2")
            .map_err(|e| e.to_string())?;

        let rows = stmt
            .query_map(params![user_id, limit], |row| {
                Ok(HistoryItem {
                    id: row.get(0)?,
                    user_id: row.get(1)?,
                    track_id: row.get(2)?,
                    track_title: row.get(3)?,
                    artist: row.get(4)?,
                    source: row.get(5)?,
                    duration_secs: row.get(6)?,
                    listened_at: row.get(7)?,
                    path_or_url: row.get(8).unwrap_or(None),
                    track_json: row.get(9).unwrap_or(None),
                })
            })
            .map_err(|e| e.to_string())?;

        Ok(rows.flatten().collect())
    }

    pub fn get_stats(&self, user_id: &str) -> Result<UserStats, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;

        let total_played: u64 = conn
            .query_row(
                "SELECT COUNT(*) FROM playback_history WHERE user_id = ?1",
                params![user_id],
                |row| row.get(0),
            )
            .unwrap_or(0);

        let favorite_count: u64 = conn
            .query_row(
                "SELECT COUNT(*) FROM user_favorites WHERE user_id = ?1",
                params![user_id],
                |row| row.get(0),
            )
            .unwrap_or(0);

        let top_artist: Option<String> = conn
            .query_row(
                "SELECT artist FROM playback_history WHERE user_id = ?1 GROUP BY artist ORDER BY COUNT(*) DESC LIMIT 1",
                params![user_id],
                |row| row.get(0),
            )
            .ok();

        Ok(UserStats {
            total_played,
            favorite_count,
            top_artist,
        })
    }

    pub fn save_chat_image(&self, id: &str, url_or_key: &str, base64_data: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute(
            "INSERT OR REPLACE INTO chat_images (id, url_or_key, base64_data, created_at) VALUES (?1, ?2, ?3, CURRENT_TIMESTAMP)",
            params![id, url_or_key, base64_data],
        )
        .map_err(|e| e.to_string())?;

        // Giữ tối đa 150 hình ảnh gần nhất để tránh phình dung lượng database
        let _ = conn.execute(
            "DELETE FROM chat_images WHERE id NOT IN (
                SELECT id FROM chat_images ORDER BY created_at DESC LIMIT 150
            )",
            [],
        );
        Ok(())
    }

    pub fn get_chat_image(&self, id_or_url: &str) -> Result<Option<String>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT base64_data FROM chat_images WHERE id = ?1 OR url_or_key = ?1 LIMIT 1")
            .map_err(|e| e.to_string())?;
        let mut rows = stmt.query(params![id_or_url]).map_err(|e| e.to_string())?;
        if let Some(row) = rows.next().map_err(|e| e.to_string())? {
            let data: String = row.get(0).map_err(|e| e.to_string())?;
            Ok(Some(data))
        } else {
            Ok(None)
        }
    }

    pub fn save_server_chat_message(
        &self,
        id: &str,
        server_id: &str,
        channel_id: &str,
        created_order: i64,
        message_json: &str,
        max_messages: usize,
    ) -> Result<(), String> {
        let mut conn = self.conn.lock().map_err(|e| e.to_string())?;
        let max_messages = max_messages.max(1).min(500) as i64;
        let tx = conn.transaction().map_err(|e| e.to_string())?;
        tx.execute(
            "INSERT OR REPLACE INTO server_chat_messages
                (id, server_id, channel_id, created_order, message_json, saved_at)
             VALUES (?1, ?2, ?3, ?4, ?5, CURRENT_TIMESTAMP)",
            params![id, server_id, channel_id, created_order, message_json],
        )
        .map_err(|e| e.to_string())?;
        tx.execute(
            "DELETE FROM server_chat_messages
             WHERE server_id = ?1
               AND id NOT IN (
                   SELECT id FROM server_chat_messages
                   WHERE server_id = ?1
                   ORDER BY created_order DESC, id DESC
                   LIMIT ?2
               )",
            params![server_id, max_messages],
        )
        .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn get_server_chat_messages(
        &self,
        server_id: &str,
        max_messages: usize,
    ) -> Result<Vec<String>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let max_messages = max_messages.max(1).min(500) as i64;
        let mut stmt = conn
            .prepare(
                "SELECT message_json FROM server_chat_messages
                 WHERE server_id = ?1
                 ORDER BY created_order DESC, id DESC
                 LIMIT ?2",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![server_id, max_messages], |row| row.get::<_, String>(0))
            .map_err(|e| e.to_string())?;
        let mut messages: Vec<String> = rows.collect::<Result<_, _>>().map_err(|e| e.to_string())?;
        messages.reverse();
        Ok(messages)
    }

    pub fn delete_server_chat_message(&self, id: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute("DELETE FROM server_chat_messages WHERE id = ?1", params![id])
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn delete_channel_chat_messages(&self, server_id: &str, channel_id: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute(
            "DELETE FROM server_chat_messages WHERE server_id = ?1 AND channel_id = ?2",
            params![server_id, channel_id],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn delete_all_server_chat_messages(&self, server_id: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute(
            "DELETE FROM server_chat_messages WHERE server_id = ?1",
            params![server_id],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn purge_expired_server_messages(&self, server_id: &str, hours: u32) -> Result<usize, String> {
        if hours == 0 {
            return Ok(0);
        }
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let threshold_ms = (std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as i64)
            - (hours as i64 * 3600 * 1000);

        let deleted = conn.execute(
            "DELETE FROM server_chat_messages 
             WHERE server_id = ?1 AND created_order < ?2",
            params![server_id, threshold_ms],
        )
        .map_err(|e| e.to_string())?;

        Ok(deleted)
    }

    // ──────── FERRUM ALPHA: DM MESSAGES, KV STORE & MEDIA CACHE ────────

    pub fn save_dm_message(
        &self,
        id: &str,
        room_id: &str,
        created_order: i64,
        message_json: &str,
        max_messages: usize,
    ) -> Result<(), String> {
        let mut conn = self.conn.lock().map_err(|e| e.to_string())?;
        let limit = max_messages.max(1).min(500) as i64;
        let tx = conn.transaction().map_err(|e| e.to_string())?;
        tx.execute(
            "INSERT OR REPLACE INTO dm_messages
                (id, room_id, created_order, message_json, saved_at)
             VALUES (?1, ?2, ?3, ?4, CURRENT_TIMESTAMP)",
            params![id, room_id, created_order, message_json],
        )
        .map_err(|e| e.to_string())?;
        tx.execute(
            "DELETE FROM dm_messages
             WHERE room_id = ?1
               AND id NOT IN (
                   SELECT id FROM dm_messages
                   WHERE room_id = ?1
                   ORDER BY created_order DESC, id DESC
                   LIMIT ?2
               )",
            params![room_id, limit],
        )
        .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn get_dm_messages(
        &self,
        room_id: &str,
        max_messages: usize,
    ) -> Result<Vec<String>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let limit = max_messages.max(1).min(500) as i64;
        let mut stmt = conn
            .prepare(
                "SELECT message_json FROM dm_messages
                 WHERE room_id = ?1
                 ORDER BY created_order DESC, id DESC
                 LIMIT ?2",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![room_id, limit], |row| row.get::<_, String>(0))
            .map_err(|e| e.to_string())?;
        let mut messages: Vec<String> = rows.collect::<Result<_, _>>().map_err(|e| e.to_string())?;
        messages.reverse();
        Ok(messages)
    }

    pub fn delete_dm_message(&self, id: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute("DELETE FROM dm_messages WHERE id = ?1", params![id])
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn clear_dm_room(&self, room_id: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute("DELETE FROM dm_messages WHERE room_id = ?1", params![room_id])
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn purge_expired_dm_messages(&self, room_id: &str, ttl_secs: u64) -> Result<usize, String> {
        if ttl_secs == 0 {
            return Ok(0);
        }
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let now_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as i64;
        let threshold_ms = now_ms - (ttl_secs as i64 * 1000);
        let deleted = conn
            .execute(
                "DELETE FROM dm_messages WHERE room_id = ?1 AND created_order < ?2",
                params![room_id, threshold_ms],
            )
            .map_err(|e| e.to_string())?;
        Ok(deleted)
    }

    pub fn list_dm_rooms(&self) -> Result<Vec<String>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT DISTINCT room_id FROM dm_messages ORDER BY room_id ASC")
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(|e| e.to_string())?;
        rows.collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())
    }

    pub fn kv_set(&self, scope: &str, key: &str, value_json: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let now_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as i64;
        conn.execute(
            "INSERT OR REPLACE INTO community_kv (scope, key, value_json, updated_at)
             VALUES (?1, ?2, ?3, ?4)",
            params![scope, key, value_json, now_ms],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn kv_get(&self, scope: &str, key: &str) -> Result<Option<String>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT value_json FROM community_kv WHERE scope = ?1 AND key = ?2 LIMIT 1")
            .map_err(|e| e.to_string())?;
        let mut rows = stmt.query(params![scope, key]).map_err(|e| e.to_string())?;
        if let Some(row) = rows.next().map_err(|e| e.to_string())? {
            Ok(Some(row.get(0).map_err(|e| e.to_string())?))
        } else {
            Ok(None)
        }
    }

    pub fn kv_delete(&self, scope: &str, key: &str) -> Result<(), String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        conn.execute(
            "DELETE FROM community_kv WHERE scope = ?1 AND key = ?2",
            params![scope, key],
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn kv_get_scope(&self, scope: &str) -> Result<Vec<(String, String)>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT key, value_json FROM community_kv WHERE scope = ?1 ORDER BY updated_at DESC")
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![scope], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })
            .map_err(|e| e.to_string())?;
        rows.collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())
    }

    pub fn media_cache_put(
        &self,
        cache_key: &str,
        kind: &str,
        data_url: &str,
        max_entries: usize,
    ) -> Result<(), String> {
        let mut conn = self.conn.lock().map_err(|e| e.to_string())?;
        let limit = max_entries.max(1).min(500) as i64;
        let now_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as i64;
        let byte_size = data_url.len() as i64;
        let tx = conn.transaction().map_err(|e| e.to_string())?;
        tx.execute(
            "INSERT OR REPLACE INTO media_cache (cache_key, kind, data_url, byte_size, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![cache_key, kind, data_url, byte_size, now_ms],
        )
        .map_err(|e| e.to_string())?;
        tx.execute(
            "DELETE FROM media_cache
             WHERE kind = ?1
               AND cache_key NOT IN (
                   SELECT cache_key FROM media_cache
                   WHERE kind = ?1
                   ORDER BY updated_at DESC
                   LIMIT ?2
               )",
            params![kind, limit],
        )
        .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())?;
        Ok(())
    }

    pub fn media_cache_get(&self, cache_key: &str) -> Result<Option<String>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let mut stmt = conn
            .prepare("SELECT data_url FROM media_cache WHERE cache_key = ?1 LIMIT 1")
            .map_err(|e| e.to_string())?;
        let mut rows = stmt.query(params![cache_key]).map_err(|e| e.to_string())?;
        if let Some(row) = rows.next().map_err(|e| e.to_string())? {
            Ok(Some(row.get(0).map_err(|e| e.to_string())?))
        } else {
            Ok(None)
        }
    }

    pub fn media_cache_list_kind(
        &self,
        kind: &str,
        limit: usize,
    ) -> Result<Vec<(String, String)>, String> {
        let conn = self.conn.lock().map_err(|e| e.to_string())?;
        let capped = limit.max(1).min(500) as i64;
        let mut stmt = conn
            .prepare(
                "SELECT cache_key, data_url FROM media_cache
                 WHERE kind = ?1
                 ORDER BY updated_at DESC
                 LIMIT ?2",
            )
            .map_err(|e| e.to_string())?;
        let rows = stmt
            .query_map(params![kind, capped], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })
            .map_err(|e| e.to_string())?;
        rows.collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn server_chat_messages_keep_only_the_latest_80() {
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(
            "CREATE TABLE server_chat_messages (
                id TEXT PRIMARY KEY,
                server_id TEXT NOT NULL,
                channel_id TEXT NOT NULL,
                created_order INTEGER NOT NULL,
                message_json TEXT NOT NULL,
                saved_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );",
        )
        .unwrap();
        let db = DatabaseManager {
            conn: Mutex::new(conn),
        };

        for order in 0..81 {
            let id = format!("msg_{order}");
            let message =
                format!(r#"{{"id":"{id}","image_url":"data:image/png;base64,abc"}}"#);
            db.save_server_chat_message(&id, "server", "channel", order, &message, 80)
                .unwrap();
        }

        let messages = db.get_server_chat_messages("server", 80).unwrap();
        assert_eq!(messages.len(), 80);
        assert!(messages[0].contains("\"id\":\"msg_1\""));
        assert!(messages[0].contains("\"image_url\""));
        assert!(messages[79].contains("\"id\":\"msg_80\""));
    }

    #[test]
    fn dm_messages_crud_and_expiration_work() {
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(
            "CREATE TABLE dm_messages (
                id TEXT PRIMARY KEY,
                room_id TEXT NOT NULL,
                created_order INTEGER NOT NULL,
                message_json TEXT NOT NULL,
                saved_at DATETIME DEFAULT CURRENT_TIMESTAMP
            );",
        )
        .unwrap();
        let db = DatabaseManager {
            conn: Mutex::new(conn),
        };

        let now_ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_millis() as i64;
        db.save_dm_message("dm_old", "dm_a__b", now_ms - 120_000, r#"{"id":"dm_old"}"#, 100)
            .unwrap();
        db.save_dm_message("dm_new", "dm_a__b", now_ms - 2_000, r#"{"id":"dm_new"}"#, 100)
            .unwrap();

        assert_eq!(db.list_dm_rooms().unwrap(), vec!["dm_a__b".to_string()]);
        let purged = db.purge_expired_dm_messages("dm_a__b", 30).unwrap();
        assert_eq!(purged, 1);

        let left = db.get_dm_messages("dm_a__b", 100).unwrap();
        assert_eq!(left.len(), 1);
        assert!(left[0].contains("dm_new"));

        db.delete_dm_message("dm_new").unwrap();
        assert!(db.get_dm_messages("dm_a__b", 100).unwrap().is_empty());

        db.save_dm_message("dm_x", "dm_a__b", now_ms, r#"{"id":"dm_x"}"#, 100)
            .unwrap();
        db.clear_dm_room("dm_a__b").unwrap();
        assert!(db.list_dm_rooms().unwrap().is_empty());
    }

    #[test]
    fn community_kv_and_media_cache_lru_work() {
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(
            "CREATE TABLE community_kv (
                scope TEXT NOT NULL,
                key TEXT NOT NULL,
                value_json TEXT NOT NULL,
                updated_at INTEGER NOT NULL,
                PRIMARY KEY (scope, key)
            );
            CREATE TABLE media_cache (
                cache_key TEXT PRIMARY KEY,
                kind TEXT NOT NULL,
                data_url TEXT NOT NULL,
                byte_size INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            );",
        )
        .unwrap();
        let db = DatabaseManager {
            conn: Mutex::new(conn),
        };

        db.kv_set("usr_1", "servers", "[{\"id\":\"srv_1\"}]").unwrap();
        assert_eq!(
            db.kv_get("usr_1", "servers").unwrap(),
            Some("[{\"id\":\"srv_1\"}]".to_string())
        );
        assert_eq!(db.kv_get_scope("usr_1").unwrap().len(), 1);
        db.kv_delete("usr_1", "servers").unwrap();
        assert_eq!(db.kv_get("usr_1", "servers").unwrap(), None);

        db.media_cache_put("avt_1", "avatar", "data:image/webp;base64,1", 2)
            .unwrap();
        std::thread::sleep(std::time::Duration::from_millis(2));
        db.media_cache_put("avt_2", "avatar", "data:image/webp;base64,2", 2)
            .unwrap();
        std::thread::sleep(std::time::Duration::from_millis(2));
        db.media_cache_put("avt_3", "avatar", "data:image/webp;base64,3", 2)
            .unwrap();

        assert_eq!(db.media_cache_get("avt_1").unwrap(), None);
        assert_eq!(db.media_cache_list_kind("avatar", 10).unwrap().len(), 2);
    }
}
