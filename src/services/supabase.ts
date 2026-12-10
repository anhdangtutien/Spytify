import { createClient, SupabaseClient } from '@supabase/supabase-js';
import { invoke } from '@tauri-apps/api/core';
import {
  UserAlbum,
  Track,
  HistoryItem,
  User,
  CommunityFileAttachment,
  MessageEditHistoryEntry,
  MessageReplyRef,
  SharedAlbumEmbed,
} from '../types';
import { encodeMessageEnvelope, decodeMessageEnvelope } from './messageEnvelope';
import { sanitizeCloudMessageRow, sanitizeCloudServer } from '../utils/communitySanitizer';
import {
  DEFAULT_API_ORIGIN,
  getApiAuthToken,
  getClientAttestationHeaders,
  registerSupabaseTokenProvider,
  resolveApiEndpoint,
  saveSpytifyApiToken,
} from './apiAuth';
import {
  sanitizeUsernameInput,
  validateUsername,
  isValidUsername,
  isOfficialSpytifyEmail,
  OFFICIAL_SPYTIFY_DISPLAY_NAME,
  validateDisplayName,
  isValidDisplayName,
  hasValidEmail,
} from '../utils/authValidation';
import { uploadFileToR2, uploadImageToR2 } from './r2Storage';

const DEFAULT_URL = import.meta.env.VITE_SUPABASE_URL || 'https://ggfbbmdyughnhrmyrwea.supabase.co';
const DEFAULT_ANON_KEY = import.meta.env.VITE_SUPABASE_ANON_KEY || 'sb_publishable_v6t5_lUSc8snoAtuntaWKQ_TBTh4nUT';
const DEFAULT_ACCOUNT_API_ENDPOINT = `${DEFAULT_API_ORIGIN}/api/account`;
const DEFAULT_COMMUNITY_API_ENDPOINT = `${DEFAULT_API_ORIGIN}/api/community`;
const DEFAULT_LIBRARY_API_ENDPOINT = `${DEFAULT_API_ORIGIN}/api/library`;

const pending2FaChallengeTokens = new Map<string, string>();

export const PUBLIC_PROFILE_SELECT_COLS =
  'id, username, display_name, avatar, banner, banner_color, bio, thought, accent_color, theme_mode, language, updated_at';

async function callCommunityApi(
  action: string,
  payload: Record<string, any> = {}
): Promise<{ status: number; data: any }> {
  const endpoint = resolveApiEndpoint(
    import.meta.env?.VITE_COMMUNITY_API_URL,
    '/api/community',
    DEFAULT_COMMUNITY_API_ENDPOINT
  );
  const token = await getApiAuthToken().catch(() => null);
  if (!token) {
    return { status: 401, data: null };
  }
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller ? setTimeout(() => controller.abort(), 9_000) : null;

  try {
    const attestHeaders = await getClientAttestationHeaders('POST', '/api/community');
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
        ...attestHeaders,
      },
      body: JSON.stringify({ action, ...payload }),
      signal: controller?.signal,
    });
    const data = await res.json().catch(() => null);
    return { status: res.status, data };
  } catch {
    return { status: 0, data: null };
  } finally {
    if (timeoutId !== null) clearTimeout(timeoutId);
  }
}

async function callLibraryApi(
  action: string,
  payload: Record<string, any> = {}
): Promise<{ status: number; data: any }> {
  const endpoint = resolveApiEndpoint(
    import.meta.env?.VITE_LIBRARY_API_URL,
    '/api/library',
    DEFAULT_LIBRARY_API_ENDPOINT
  );
  const token = await getApiAuthToken().catch(() => null);
  if (!token) {
    return { status: 401, data: null };
  }
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller ? setTimeout(() => controller.abort(), 9_000) : null;

  try {
    const attestHeaders = await getClientAttestationHeaders('POST', '/api/library');
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
        ...attestHeaders,
      },
      body: JSON.stringify({ action, ...payload }),
      signal: controller?.signal,
    });
    const data = await res.json().catch(() => null);
    return { status: res.status, data };
  } catch {
    return { status: 0, data: null };
  } finally {
    if (timeoutId !== null) clearTimeout(timeoutId);
  }
}

async function callAccountApi(
  action: string,
  payload: Record<string, any> = {},
  explicitBearerToken?: string | null
): Promise<{ status: number; data: any }> {
  const endpoint = resolveApiEndpoint(
    import.meta.env?.VITE_ACCOUNT_API_URL,
    '/api/account',
    DEFAULT_ACCOUNT_API_ENDPOINT
  );
  const token = explicitBearerToken?.trim() || (await getApiAuthToken().catch(() => null));
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller ? setTimeout(() => controller.abort(), 9_000) : null;

  try {
    const attestHeaders = await getClientAttestationHeaders('POST', '/api/account');
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      ...attestHeaders,
    };
    if (token) {
      headers.Authorization = `Bearer ${token}`;
    }
    const res = await fetch(endpoint, {
      method: 'POST',
      headers,
      body: JSON.stringify({ action, ...payload }),
      signal: controller?.signal,
    });
    const data = await res.json().catch(() => null);
    return { status: res.status, data };
  } catch {
    return { status: 503, data: null };
  } finally {
    if (timeoutId !== null) clearTimeout(timeoutId);
  }
}

export interface SupabaseConfig {
  url: string;
  anonKey: string;
}

export function cleanSupabaseUrl(raw: string): string {
  if (!raw) return '';
  let clean = raw.trim();
  clean = clean.replace(/^["']|["']$/g, '').trim();
  clean = clean.replace(/\/+$/, '');
  clean = clean.replace(/\/rest\/v1\/?$/, '');
  return clean.replace(/\/+$/, '');
}

export function cleanSupabaseKey(raw: string): string {
  if (!raw) return '';
  let clean = raw.trim();
  clean = clean.replace(/^["']|["']$/g, '').trim();
  return clean;
}

/**
 * Returns active config: uses custom user-provided database if configured,
 * otherwise transparently falls back to system default.
 */
export function getStoredSupabaseConfig(): SupabaseConfig {
  const customUrl = localStorage.getItem('spytify_supabase_url');
  const customKey = localStorage.getItem('spytify_supabase_anon_key');

  if (customUrl && customKey && !customUrl.includes('example-spytify')) {
    return {
      url: cleanSupabaseUrl(customUrl),
      anonKey: cleanSupabaseKey(customKey),
    };
  }

  return {
    url: cleanSupabaseUrl(DEFAULT_URL),
    anonKey: cleanSupabaseKey(DEFAULT_ANON_KEY),
  };
}

/**
 * Returns ONLY custom user-provided database settings.
 * If user hasn't set custom database, returns empty strings so system default
 * keys are NEVER leaked or visible in the UI form fields!
 */
export function getCustomSupabaseConfig(): { url: string; anonKey: string; isCustom: boolean } {
  const customUrl = localStorage.getItem('spytify_supabase_url') || '';
  const customKey = localStorage.getItem('spytify_supabase_anon_key') || '';
  const isCustom = Boolean(customUrl && customKey && !customUrl.includes('example-spytify'));
  return {
    url: isCustom ? customUrl : '',
    anonKey: isCustom ? customKey : '',
    isCustom,
  };
}

export function saveStoredSupabaseConfig(url: string, anonKey: string): void {
  const cleanedUrl = cleanSupabaseUrl(url);
  if (cleanedUrl && anonKey.trim()) {
    localStorage.setItem('spytify_supabase_url', cleanedUrl);
    localStorage.setItem('spytify_supabase_anon_key', anonKey.trim());
  } else {
    localStorage.removeItem('spytify_supabase_url');
    localStorage.removeItem('spytify_supabase_anon_key');
  }
  cachedClient = null; // Reset client
}

export function resetToDefaultSupabase(): void {
  localStorage.removeItem('spytify_supabase_url');
  localStorage.removeItem('spytify_supabase_anon_key');
  cachedClient = null;
}

const memoryAuthStorage = new Map<string, string>();

const safeAuthStorage = {
  getItem: (key: string): string | null => {
    try {
      return window.localStorage.getItem(key) ?? memoryAuthStorage.get(key) ?? null;
    } catch {
      return memoryAuthStorage.get(key) ?? null;
    }
  },
  setItem: (key: string, value: string): void => {
    memoryAuthStorage.set(key, value);
    try {
      window.localStorage.setItem(key, value);
    } catch {
      // Ignore QuotaExceededError when localStorage is full; in-memory + SQLite still persist the session.
    }
  },
  removeItem: (key: string): void => {
    memoryAuthStorage.delete(key);
    try {
      window.localStorage.removeItem(key);
    } catch {
      // Ignore storage errors
    }
  },
};

let cachedClient: SupabaseClient | null = null;

export function getSupabaseClient(): SupabaseClient | null {
  if (cachedClient) return cachedClient;

  const config = getStoredSupabaseConfig();
  if (!config.url || !config.anonKey || config.url.includes('example-spytify')) {
    return null;
  }

  try {
    cachedClient = createClient(config.url, config.anonKey, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        flowType: 'pkce',
        detectSessionInUrl: true,
        storage: safeAuthStorage,
      },
    });
    return cachedClient;
  } catch (err) {
    console.error('Failed to initialize Supabase client:', err);
    return null;
  }
}

export function isSupabaseConfigured(): boolean {
  return getSupabaseClient() !== null;
}

registerSupabaseTokenProvider(async () => {
  try {
    const client = getSupabaseClient();
    if (!client) return null;
    const { data } = await client.auth.getSession();
    return data?.session?.access_token?.trim() || null;
  } catch {
    return null;
  }
});

export const SUPABASE_SCHEMA_SQL = `-- 🕵️‍♂️ SPYTIFY SPEC-OPS // SUPABASE CLOUD DATABASE SCHEMA
CREATE TABLE IF NOT EXISTS public.spytify_profiles (
    id TEXT PRIMARY KEY,
    username TEXT,
    display_name TEXT,
    email TEXT,
    password_hash TEXT,
    salt TEXT,
    google_id TEXT,
    avatar TEXT,
    bio TEXT,
    accent_color TEXT DEFAULT '#FF2A55',
    theme_mode TEXT DEFAULT 'dark',
    language TEXT DEFAULT 'vi',
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now())
);

-- Backward-compatibility migrations for existing tables
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS password_hash TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS salt TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS google_id TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS bio TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS thought TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS banner TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS banner_color TEXT;

CREATE TABLE IF NOT EXISTS public.spytify_albums (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    title TEXT NOT NULL,
    description TEXT,
    tracks JSONB DEFAULT '[]'::jsonb,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now())
);
CREATE INDEX IF NOT EXISTS idx_spytify_albums_user_id ON public.spytify_albums(user_id);

CREATE TABLE IF NOT EXISTS public.spytify_favorites (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    track_id TEXT NOT NULL,
    track_json JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now())
);
CREATE INDEX IF NOT EXISTS idx_spytify_favs_user_id ON public.spytify_favorites(user_id);

CREATE TABLE IF NOT EXISTS public.spytify_history (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    track_id TEXT NOT NULL,
    track_title TEXT NOT NULL,
    artist TEXT NOT NULL,
    source TEXT NOT NULL,
    duration_secs INTEGER NOT NULL,
    path_or_url TEXT,
    cover_art TEXT,
    track_json JSONB,
    listened_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now())
);
CREATE INDEX IF NOT EXISTS idx_spytify_history_user_id ON public.spytify_history(user_id);

ALTER TABLE public.spytify_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_albums ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_favorites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read-write for spytify_profiles" ON public.spytify_profiles;
CREATE POLICY "Allow public read-write for spytify_profiles" ON public.spytify_profiles FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow public read-write for spytify_albums" ON public.spytify_albums;
CREATE POLICY "Allow public read-write for spytify_albums" ON public.spytify_albums FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow public read-write for spytify_favorites" ON public.spytify_favorites;
CREATE POLICY "Allow public read-write for spytify_favorites" ON public.spytify_favorites FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow public read-write for spytify_history" ON public.spytify_history;
CREATE POLICY "Allow public read-write for spytify_history" ON public.spytify_history FOR ALL USING (true) WITH CHECK (true);

-- Bảng lưu tin nhắn riêng (Direct Messages 1-1), tự động giới hạn tối đa 80 tin nhắn gần nhất mỗi phòng
CREATE TABLE IF NOT EXISTS public.spytify_direct_messages (
    id TEXT PRIMARY KEY,
    room_id TEXT NOT NULL,
    sender_id TEXT NOT NULL,
    receiver_id TEXT NOT NULL,
    sender_username TEXT,
    sender_display_name TEXT,
    sender_avatar TEXT,
    content TEXT NOT NULL,
    track_embed JSONB,
    image_url TEXT,
    created_at TEXT,
    sent_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now())
);
ALTER TABLE public.spytify_direct_messages ADD COLUMN IF NOT EXISTS image_url TEXT;
CREATE INDEX IF NOT EXISTS idx_spytify_dm_room_sent ON public.spytify_direct_messages(room_id, sent_at DESC);
CREATE INDEX IF NOT EXISTS idx_spytify_dm_receiver_sent ON public.spytify_direct_messages(receiver_id, sent_at DESC);
CREATE TABLE IF NOT EXISTS public.spytify_community_servers (
    id TEXT PRIMARY KEY,
    owner_id TEXT NOT NULL,
    server_data JSONB NOT NULL,
    deleted BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now())
);
ALTER TABLE public.spytify_community_servers ADD COLUMN IF NOT EXISTS deleted BOOLEAN NOT NULL DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS idx_spytify_community_servers_owner ON public.spytify_community_servers(owner_id);

CREATE TABLE IF NOT EXISTS public.spytify_community_messages (
    id TEXT PRIMARY KEY,
    server_id TEXT NOT NULL,
    channel_id TEXT NOT NULL,
    sender_id TEXT NOT NULL,
    sender_username TEXT,
    sender_display_name TEXT,
    sender_avatar TEXT,
    content TEXT NOT NULL,
    track_embed JSONB,
    image_url TEXT,
    file_attachment JSONB,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now()),
    sent_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now())
);
CREATE INDEX IF NOT EXISTS idx_spytify_community_messages_room_sent ON public.spytify_community_messages(server_id, channel_id, sent_at DESC);

CREATE TABLE IF NOT EXISTS public.spytify_community_invites (
    id TEXT PRIMARY KEY,
    server_id TEXT NOT NULL,
    sender_id TEXT NOT NULL,
    receiver_id TEXT NOT NULL,
    invite_data JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now())
);
CREATE INDEX IF NOT EXISTS idx_spytify_community_invites_receiver ON public.spytify_community_invites(receiver_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_spytify_community_invites_sender ON public.spytify_community_invites(sender_id, updated_at DESC);
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.spytify_profiles TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.spytify_albums TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.spytify_favorites TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.spytify_history TO anon, authenticated;
-- Community & DM tables: reads via anon/realtime only; all mutations go through authenticated /api/community (service_role)
GRANT SELECT ON public.spytify_direct_messages TO anon, authenticated;
GRANT SELECT ON public.spytify_community_servers TO anon, authenticated;
GRANT SELECT ON public.spytify_community_messages TO anon, authenticated;
GRANT SELECT ON public.spytify_community_invites TO anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.spytify_direct_messages FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.spytify_community_servers FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.spytify_community_messages FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.spytify_community_invites FROM anon, authenticated;
ALTER TABLE public.spytify_direct_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_community_servers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_community_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_community_invites ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow public read-write for spytify_direct_messages" ON public.spytify_direct_messages;
DROP POLICY IF EXISTS "Allow public read for spytify_direct_messages" ON public.spytify_direct_messages;
CREATE POLICY "Allow public read for spytify_direct_messages" ON public.spytify_direct_messages FOR SELECT USING (true);
DROP POLICY IF EXISTS "Allow public read-write for spytify_community_servers" ON public.spytify_community_servers;
DROP POLICY IF EXISTS "Allow public read for spytify_community_servers" ON public.spytify_community_servers;
CREATE POLICY "Allow public read for spytify_community_servers" ON public.spytify_community_servers FOR SELECT USING (true);
DROP POLICY IF EXISTS "Allow public read-write for spytify_community_messages" ON public.spytify_community_messages;
DROP POLICY IF EXISTS "Allow public read for spytify_community_messages" ON public.spytify_community_messages;
CREATE POLICY "Allow public read for spytify_community_messages" ON public.spytify_community_messages FOR SELECT USING (true);
DROP POLICY IF EXISTS "Allow public read-write for spytify_community_invites" ON public.spytify_community_invites;
DROP POLICY IF EXISTS "Allow public read for spytify_community_invites" ON public.spytify_community_invites;
CREATE POLICY "Allow public read for spytify_community_invites" ON public.spytify_community_invites FOR SELECT USING (true);

-- Private storage for files shared in server chat (maximum 1 MiB per file)
INSERT INTO storage.buckets (id, name, public, file_size_limit)
VALUES ('spytify-chat-files', 'spytify-chat-files', false, 1048576)
ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 1048576;

GRANT USAGE ON SCHEMA storage TO anon, authenticated;
GRANT SELECT, INSERT ON storage.objects TO anon, authenticated;
DROP POLICY IF EXISTS "Spytify chat files read" ON storage.objects;
CREATE POLICY "Spytify chat files read" ON storage.objects
FOR SELECT TO anon, authenticated
USING (bucket_id = 'spytify-chat-files');

DROP POLICY IF EXISTS "Spytify chat files upload" ON storage.objects;
CREATE POLICY "Spytify chat files upload" ON storage.objects
FOR INSERT TO anon, authenticated
WITH CHECK (bucket_id = 'spytify-chat-files');

-- Public cached storage for compressed images shared in chat/DM (maximum 512 KiB per image)
INSERT INTO storage.buckets (id, name, public, file_size_limit)
VALUES ('spytify-chat-images', 'spytify-chat-images', true, 524288)
ON CONFLICT (id) DO UPDATE SET public = true, file_size_limit = 524288;

DROP POLICY IF EXISTS "Spytify chat images read" ON storage.objects;
CREATE POLICY "Spytify chat images read" ON storage.objects
FOR SELECT TO anon, authenticated
USING (bucket_id = 'spytify-chat-images');

DROP POLICY IF EXISTS "Spytify chat images upload" ON storage.objects;
CREATE POLICY "Spytify chat images upload" ON storage.objects
FOR INSERT TO anon, authenticated
WITH CHECK (bucket_id = 'spytify-chat-images');
`;

export const MAX_CHAT_FILE_SIZE = 1024 * 1024;
const CHAT_FILES_BUCKET = 'spytify-chat-files';
const CHAT_IMAGES_BUCKET = 'spytify-chat-images';
let chatImagesBucketUnavailable = false;

export async function uploadChatImage(
  scopeId: string,
  channelId: string,
  dataUrl: string
): Promise<string> {
  if (!dataUrl || !dataUrl.startsWith('data:image/')) {
    return dataUrl;
  }

  const r2Url = await uploadImageToR2(
    'chat',
    `${scopeId || 'general'}/${channelId || 'room'}`,
    dataUrl
  );
  if (r2Url) {
    return r2Url;
  }

  if (chatImagesBucketUnavailable) {
    return dataUrl;
  }
  const client = getSupabaseClient();
  if (!client) return dataUrl;

  const match = /^data:(image\/[a-zA-Z0-9.+-]+);base64,(.+)$/.exec(dataUrl);
  if (!match) return dataUrl;

  const mimeType = match[1].toLowerCase();
  const base64Data = match[2];
  const ext =
    mimeType.includes('webp')
      ? 'webp'
      : mimeType.includes('png')
      ? 'png'
      : mimeType.includes('gif')
      ? 'gif'
      : 'jpg';

  try {
    const binaryStr = atob(base64Data);
    const bytes = new Uint8Array(binaryStr.length);
    for (let i = 0; i < binaryStr.length; i += 1) {
      bytes[i] = binaryStr.charCodeAt(i);
    }
    const blob = new Blob([bytes], { type: mimeType });
    const id =
      typeof crypto !== 'undefined' && 'randomUUID' in crypto
        ? crypto.randomUUID()
        : `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
    const storagePath = `${encodeURIComponent(scopeId || 'general')}/${encodeURIComponent(channelId || 'room')}/${id}.${ext}`;

    const { error } = await client.storage.from(CHAT_IMAGES_BUCKET).upload(storagePath, blob, {
      contentType: mimeType,
      cacheControl: '31536000',
      upsert: false,
    });
    if (error) {
      if (/bucket not found|not found|row-level security|violates/i.test(error.message)) {
        chatImagesBucketUnavailable = true;
      }
      console.warn('Chat image Storage upload fell back to inline payload:', error.message);
      return dataUrl;
    }

    const { data } = client.storage.from(CHAT_IMAGES_BUCKET).getPublicUrl(storagePath);
    return data?.publicUrl || dataUrl;
  } catch (err) {
    console.warn('Chat image upload exception; keeping inline payload:', err);
    return dataUrl;
  }
}

export async function uploadChatFile(
  serverId: string,
  channelId: string,
  file: File
): Promise<CommunityFileAttachment> {
  if (file.size > MAX_CHAT_FILE_SIZE) {
    throw new Error('Tệp vượt quá giới hạn 1 MiB.');
  }

  const safeName = file.name.replace(/[\\/\u0000-\u001f]/g, '_').slice(0, 180) || 'file';
  const id = typeof crypto !== 'undefined' && 'randomUUID' in crypto
    ? crypto.randomUUID()
    : `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  const storagePath = `${encodeURIComponent(serverId)}/${encodeURIComponent(channelId)}/${id}-${safeName}`;

  const r2Uploaded = await uploadFileToR2(`${serverId}/${channelId}`, file);
  if (r2Uploaded?.url) {
    return {
      name: file.name,
      mime_type: file.type || 'application/octet-stream',
      size: file.size,
      storage_path: storagePath,
      public_url: r2Uploaded.url,
    };
  }

  const client = getSupabaseClient();
  if (!client) {
    throw new Error('Chưa kết nối được Supabase để tải tệp lên.');
  }

  const { error } = await client.storage.from(CHAT_FILES_BUCKET).upload(storagePath, file, {
    contentType: file.type || 'application/octet-stream',
    upsert: false,
  });
  if (error) {
    const setupHint = /bucket not found/i.test(error.message)
      ? ' Hãy chạy lại SQL cài đặt Supabase trong phần Cài đặt.'
      : '';
    throw new Error(`Không tải được tệp lên: ${error.message}.${setupHint}`);
  }

  return {
    name: file.name,
    mime_type: file.type || 'application/octet-stream',
    size: file.size,
    storage_path: storagePath,
  };
}

export async function downloadChatFile(storagePath: string, publicUrl?: string): Promise<Blob> {
  if (!storagePath || storagePath.startsWith('/') || storagePath.split('/').includes('..')) {
    throw new Error('Đường dẫn tệp không hợp lệ.');
  }
  if (publicUrl && /^https?:\/\//i.test(publicUrl)) {
    const res = await fetch(publicUrl);
    if (res.ok) {
      return await res.blob();
    }
    throw new Error(`Không tải được tệp từ R2 (${res.status}).`);
  }
  const client = getSupabaseClient();
  if (!client) {
    throw new Error('Chưa kết nối được Supabase để tải tệp xuống.');
  }
  const { data, error } = await client.storage.from(CHAT_FILES_BUCKET).download(storagePath);
  if (error || !data) {
    throw new Error(`Không tải được tệp: ${error?.message || 'Không tìm thấy tệp.'}`);
  }
  return data;
}

export async function testSupabaseConnection(): Promise<{ success: boolean; message: string }> {
  const client = getSupabaseClient();
  if (!client) {
    return { success: false, message: 'Chưa cấu hình URL hoặc Anon Key hợp lệ.' };
  }
  try {
    const { error } = await client.from('spytify_profiles').select('id').limit(1);
    if (error) {
      if (error.code === '42P01' || error.message.includes('relation') || error.message.includes('does not exist')) {
        return {
          success: false,
          message: 'Kết nối được nhưng các bảng chưa được tạo. Hãy bấm "Sao chép mã SQL" và chạy trong Supabase SQL Editor.',
        };
      }
      if (error.message.includes('password_hash') || error.code === 'PGRST204') {
        return {
          success: false,
          message: 'Bảng spytify_profiles đang thiếu cột đồng bộ tài khoản (password_hash). Hãy chạy câu lệnh ALTER TABLE trong Supabase SQL Editor.',
        };
      }
      return { success: false, message: `Lỗi kết nối Supabase: ${error.message}` };
    }
    return { success: true, message: '🟢 Kết nối đám mây Supabase thành công và các bảng đã sẵn sàng!' };
  } catch (err: any) {
    return { success: false, message: `Không thể kết nối máy chủ: ${err?.message || err}` };
  }
}

// ──────────────── CLOUD DATA SYNC OPERATIONS ────────────────

export interface CloudUserData {
  albums: UserAlbum[];
  albumsLoadedFromCloud?: boolean;
  favorites: Track[];
  history?: HistoryItem[];
  username?: string;
  displayName?: string;
  email?: string;
  avatar?: string;
  banner?: string | null;
  bannerColor?: string | null;
  bio?: string;
  thought?: string;
  accentColor?: string;
  themeMode?: 'dark' | 'light';
  language?: string;
}

/**
 * Registers / Syncs user account credentials to Supabase Cloud
 */
/**
 * Returns true only for genuine 64-char SHA-256 hex password hashes
 * (treats 'GOOGLE_OAUTH', 'GOOGLE_AUTO_KEY', empty strings, etc. as unset passwords).
 */
export function isRealPasswordHash(hash?: string | null): boolean {
  if (!hash || typeof hash !== 'string') return false;
  return /^[0-9a-f]{64}$/i.test(hash.trim());
}

export async function cloudRegisterUser(
  user: User,
  email: string | null,
  passwordHash: string,
  salt: string,
  googleId?: string | null
): Promise<boolean> {
  const apiRes = await callAccountApi('register', {
    id: user.id,
    username: user.username,
    displayName: user.display_name,
    email: email || null,
    passwordHash,
    salt,
    googleId: googleId || null,
    avatar: user.avatar || null,
  });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (typeof apiRes.data?.token === 'string' && apiRes.data.token.trim()) {
      saveSpytifyApiToken(apiRes.data.token);
    }
    return true;
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    return false;
  }

  const client = getSupabaseClient();
  if (!client || !user) return false;

  try {
    const { data: existingProfile, error: existingProfileError } = await client
      .from('spytify_profiles')
      .select('avatar, bio, thought, password_hash, salt, google_id')
      .eq('id', user.id)
      .maybeSingle();
    if (existingProfileError) throw existingProfileError;

    const keepExistingPassword =
      Boolean(existingProfile) &&
      isRealPasswordHash(existingProfile?.password_hash) &&
      !isRealPasswordHash(passwordHash);

    const { error } = await client.from('spytify_profiles').upsert({
      id: user.id,
      username: user.username,
      display_name: user.display_name,
      email: email || null,
      password_hash: keepExistingPassword && existingProfile ? existingProfile.password_hash : passwordHash,
      salt: keepExistingPassword && existingProfile ? existingProfile.salt : salt,
      google_id: googleId || existingProfile?.google_id || null,
      avatar: user.avatar || existingProfile?.avatar || null,
      ...(existingProfile
        ? { bio: existingProfile.bio, thought: existingProfile.thought }
        : user.bio !== undefined
          ? { bio: user.bio, thought: user.thought ?? user.custom_status ?? null }
          : {}),
      updated_at: new Date().toISOString(),
    }, { onConflict: 'id' });

    if (error) {
      console.warn('Supabase cloudRegisterUser warning:', error);
      return false;
    }
    return true;
  } catch (err) {
    console.error('Supabase cloudRegisterUser error:', err);
    return false;
  }
}

/**
 * Searches for a user profile by email in Supabase Cloud
 */
export async function cloudFindUserByEmail(email: string): Promise<{ id: string; username: string; display_name: string; email: string } | null> {
  if (!email) return null;
  const cleanEmail = email.trim().toLowerCase();
  const apiRes = await callAccountApi('lookup_account', { identifier: cleanEmail });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (!apiRes.data.found) return null;
    return {
      id: apiRes.data.id,
      username: apiRes.data.username || cleanEmail.split('@')[0],
      display_name: apiRes.data.displayName || apiRes.data.username || 'Operative',
      email: apiRes.data.email || cleanEmail,
    };
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    return null;
  }

  const client = getSupabaseClient();
  if (!client) return null;
  try {
    const { data, error } = await client
      .from('spytify_profiles')
      .select('id, username, display_name, email')
      .ilike('email', cleanEmail)
      .maybeSingle();
    if (error || !data) return null;
    return {
      id: data.id,
      username: data.username || cleanEmail.split('@')[0],
      display_name: data.display_name || data.username || 'Operative',
      email: data.email || cleanEmail,
    };
  } catch {
    return null;
  }
}

/**
 * Searches for a user profile by username or email in Supabase Cloud
 */
export async function cloudFindUserByUsernameOrEmail(identifier: string): Promise<{
  id: string;
  username: string;
  display_name: string;
  email: string;
  two_factor_enabled?: boolean;
  two_factor_secret?: string | null;
  two_factor_scope?: 'both' | 'login' | 'reset_password' | null;
} | null> {
  if (!identifier) return null;
  const raw = identifier.trim().toLowerCase();
  const isEmail = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(raw);
  const clean = isEmail ? raw : raw.replace(/^@+/, '');
  if (!clean) return null;

  const apiRes = await callAccountApi('lookup_account', { identifier: raw });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (!apiRes.data.found) return null;
    return {
      id: apiRes.data.id,
      username: apiRes.data.username || clean,
      display_name: apiRes.data.displayName || apiRes.data.username || 'Operative',
      email: apiRes.data.email || (isEmail ? clean : ''),
      two_factor_enabled: Boolean(apiRes.data.has2Fa),
      two_factor_secret: null,
      two_factor_scope: apiRes.data.twoFactorScope || 'both',
    };
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    return null;
  }

  const client = getSupabaseClient();
  if (!client) return null;
  try {
    const query = client
      .from('spytify_profiles')
      .select('id, username, display_name, email, two_factor_enabled, two_factor_secret, two_factor_scope');
    const { data, error } = isEmail
      ? await query.ilike('email', clean).maybeSingle()
      : await query.ilike('username', clean).maybeSingle();
    if (error || !data) return null;
    return {
      id: data.id,
      username: data.username || clean,
      display_name: data.display_name || data.username || 'Operative',
      email: data.email || (isEmail ? clean : ''),
      two_factor_enabled: data.two_factor_enabled,
      two_factor_secret: data.two_factor_secret,
      two_factor_scope: data.two_factor_scope,
    };
  } catch {
    return null;
  }
}

export async function cloudVerifyTwoFactorCode(userId: string, code: string): Promise<boolean | null> {
  const challengeToken = pending2FaChallengeTokens.get(userId);
  const apiRes = await callAccountApi('verify_2fa', {
    userId,
    code,
    ...(challengeToken ? { challengeToken } : {}),
  });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (apiRes.data.valid && typeof apiRes.data?.token === 'string' && apiRes.data.token.trim()) {
      saveSpytifyApiToken(apiRes.data.token);
      pending2FaChallengeTokens.delete(userId);
    }
    return Boolean(apiRes.data.valid);
  }
  return null;
}

/**
 * Updates password hash & salt for a user in Supabase Cloud via /api/account
 */
export async function cloudResetUserPassword(
  userId: string,
  passwordHash: string,
  salt: string,
  options?: {
    newPasswordPlain?: string;
    currentPasswordPlain?: string;
    otpAccessToken?: string | null;
    totpCode?: string | null;
    onError?: (message: string, status: number) => void;
  }
): Promise<boolean> {
  if (!userId) return false;

  const isRecoveryReset = Boolean(options?.otpAccessToken || options?.totpCode);
  const apiRes = await callAccountApi(
    isRecoveryReset ? 'reset_password' : 'change_password',
    {
      userId,
      newPassword: options?.newPasswordPlain || undefined,
      newPasswordHash: passwordHash,
      newSalt: salt,
      currentPassword: options?.currentPasswordPlain || undefined,
      totpCode: options?.totpCode || undefined,
    },
    options?.otpAccessToken || undefined
  );
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (typeof apiRes.data?.token === 'string' && apiRes.data.token.trim()) {
      saveSpytifyApiToken(apiRes.data.token);
    }
    return true;
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    options?.onError?.(apiRes.data?.error || `HTTP ${apiRes.status}`, apiRes.status);
    return false;
  }

  const client = getSupabaseClient();
  if (!client) return false;
  try {
    const { error } = await client
      .from('spytify_profiles')
      .update({
        password_hash: passwordHash,
        salt: salt,
        updated_at: new Date().toISOString(),
      })
      .eq('id', userId);
    return !error;
  } catch (err) {
    console.error('Failed to reset cloud password:', err);
    return false;
  }
}

/**
 * Updates 2FA status in Supabase Cloud
 */
export async function cloudSetTwoFactor(
  userId: string,
  secret: string,
  enabled: boolean,
  scope: 'both' | 'login' | 'reset_password' = 'both'
): Promise<boolean> {
  if (!userId) return false;
  const apiRes = await callAccountApi('set_two_factor', { userId, secret, enabled, scope });
  if (apiRes.status === 200 && apiRes.data?.ok) return true;
  if (apiRes.status !== 503 && apiRes.status !== 404) return false;

  const client = getSupabaseClient();
  if (!client) return false;
  try {
    const { error } = await client
      .from('spytify_profiles')
      .update({
        two_factor_secret: secret,
        two_factor_enabled: enabled,
        two_factor_scope: scope,
        updated_at: new Date().toISOString(),
      })
      .eq('id', userId);
    return !error;
  } catch (err) {
    console.warn('Could not update 2FA in Supabase:', err);
    return false;
  }
}

/**
 * Updates 2FA scope in Supabase Cloud ('both' | 'login' | 'reset_password')
 */
export async function cloudSetTwoFactorScope(
  userId: string,
  scope: 'both' | 'login' | 'reset_password'
): Promise<boolean> {
  if (!userId) return false;
  const apiRes = await callAccountApi('set_two_factor', { userId, scope });
  if (apiRes.status === 200 && apiRes.data?.ok) return true;
  if (apiRes.status !== 503 && apiRes.status !== 404) return false;

  const client = getSupabaseClient();
  if (!client) return false;
  try {
    const { error } = await client
      .from('spytify_profiles')
      .update({
        two_factor_scope: scope,
        updated_at: new Date().toISOString(),
      })
      .eq('id', userId);
    return !error;
  } catch (err) {
    console.warn('Could not update 2FA scope in Supabase:', err);
    return false;
  }
}

/**
 * Authenticates user against /api/account (or Supabase Cloud fallback) when local SQLite lacks the account
 */
export async function cloudLoginUser(identifier: string, passwordPlain: string): Promise<User | null> {
  if (!identifier) return null;

  const apiRes = await callAccountApi('login', { identifier: identifier.trim(), password: passwordPlain });
  if (apiRes.status === 200 && apiRes.data?.ok && apiRes.data?.profile?.id) {
    const prof = apiRes.data.profile;
    if (typeof apiRes.data?.token === 'string' && apiRes.data.token.trim()) {
      saveSpytifyApiToken(apiRes.data.token);
      pending2FaChallengeTokens.delete(prof.id);
    } else if (
      apiRes.data?.requires2fa &&
      typeof apiRes.data?.twoFactorChallengeToken === 'string' &&
      apiRes.data.twoFactorChallengeToken.trim()
    ) {
      pending2FaChallengeTokens.set(prof.id, apiRes.data.twoFactorChallengeToken.trim());
    }
    const localSalt =
      typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
        ? crypto.randomUUID()
        : String(Date.now());
    const localHash = await invoke<string>('auth_hash_password', {
      password: passwordPlain,
      salt: localSalt,
    });
    const importedUser = await invoke<User>('auth_import_user', {
      id: prof.id,
      username: prof.username || identifier.trim(),
      email: apiRes.data.email || null,
      passwordHash: localHash,
      salt: localSalt,
      displayName: prof.display_name || prof.username || identifier.trim(),
      avatar: prof.avatar || null,
    });
    importedUser.two_factor_enabled = Boolean(apiRes.data.twoFactorEnabled);
    importedUser.two_factor_scope = apiRes.data.twoFactorScope || 'both';
    if (prof.bio) importedUser.bio = prof.bio;
    if (prof.thought) importedUser.thought = prof.thought;
    return importedUser;
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    return null;
  }

  const client = getSupabaseClient();
  if (!client) return null;

  try {
    const cleanId = identifier.trim().toLowerCase();
    const cleanUsername = cleanId.replace(/^@+/, '');
    const { data: profile, error } = await client
      .from('spytify_profiles')
      .select('*')
      .or(`username.ilike.${cleanUsername},email.ilike.${cleanId}`)
      .maybeSingle();

    if (error || !profile) {
      return null;
    }

    if (!profile.password_hash || !profile.salt) {
      return null;
    }

    // Verify password hash
    const computedHash = await invoke<string>('auth_hash_password', {
      password: passwordPlain,
      salt: profile.salt,
    });

    if (computedHash !== profile.password_hash) {
      return null;
    }

    const importedUser = await invoke<User>('auth_import_user', {
      id: profile.id,
      username: profile.username || cleanId,
      email: profile.email || null,
      passwordHash: profile.password_hash,
      salt: profile.salt,
      displayName: profile.display_name || profile.username || cleanId,
      avatar: profile.avatar || null,
    });

    if (profile.two_factor_enabled && profile.two_factor_secret) {
      const scope = profile.two_factor_scope || 'both';
      await invoke('auth_set_two_factor', {
        userId: profile.id,
        secret: profile.two_factor_secret,
        enabled: true,
        scope,
      }).catch(console.warn);
      importedUser.two_factor_enabled = true;
      importedUser.two_factor_secret = profile.two_factor_secret;
      importedUser.two_factor_scope = scope;
    }

    return importedUser;
  } catch (err) {
    console.error('Supabase cloudLoginUser error:', err);
    return null;
  }
}

/**
 * Resolves a verified Google OAuth2 account against Supabase spytify_profiles & local SQLite.
 * - If an existing email/password account matches the Gmail, preserves its ID, username, password, 2FA & cloud data and links google_id.
 * - Otherwise creates a deterministic usr_... account and syncs it to Supabase Cloud.
 */
function normalizeGoogleAvatarUrl(raw?: string | null): string | null {
  if (!raw || typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  if (trimmed.includes('googleusercontent.com')) {
    return trimmed.replace(/=s\d+(-c)?$/i, '=s256-c');
  }
  return trimmed;
}

/**
 * Extracts Google profile picture from Supabase Auth session user metadata, identities,
 * or falls back to Google OAuth2 userinfo endpoint using provider_token.
 */
export async function extractGoogleAvatarFromSessionUser(
  sessionUser: any,
  providerToken?: string | null
): Promise<string | null> {
  if (!sessionUser) return null;
  const meta = sessionUser.user_metadata || {};
  const identities: any[] = Array.isArray(sessionUser.identities) ? sessionUser.identities : [];
  const googleIdentity = identities.find((id: any) => id?.provider === 'google');

  const candidate =
    normalizeGoogleAvatarUrl(meta.avatar_url) ||
    normalizeGoogleAvatarUrl(meta.picture) ||
    normalizeGoogleAvatarUrl(googleIdentity?.identity_data?.avatar_url) ||
    normalizeGoogleAvatarUrl(googleIdentity?.identity_data?.picture) ||
    identities
      .map(
        (id: any) =>
          normalizeGoogleAvatarUrl(id?.identity_data?.avatar_url) ||
          normalizeGoogleAvatarUrl(id?.identity_data?.picture)
      )
      .find(Boolean) ||
    null;

  if (candidate) return candidate;

  if (providerToken && typeof fetch === 'function') {
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 3000);
      const res = await fetch('https://www.googleapis.com/oauth2/v3/userinfo', {
        headers: { Authorization: `Bearer ${providerToken}` },
        signal: controller.signal,
      });
      clearTimeout(timer);
      if (res.ok) {
        const info = await res.json();
        return normalizeGoogleAvatarUrl(info?.picture);
      }
    } catch {}
  }
  return null;
}

/**
 * Fetches basic profile info (including Google avatar) for a batch of user IDs.
 */
export async function cloudFetchProfilesBasicByIds(
  userIds: string[]
): Promise<Record<string, { avatar?: string | null; display_name?: string | null; email?: string | null; username?: string | null }>> {
  const client = getSupabaseClient();
  const map: Record<string, { avatar?: string | null; display_name?: string | null; email?: string | null; username?: string | null }> = {};
  if (!client || !userIds.length) return map;
  try {
    const cleanIds = Array.from(new Set(userIds.filter(Boolean))).slice(0, 60);
    const { data, error } = await client
      .from('spytify_profiles')
      .select('id, username, display_name, avatar')
      .in('id', cleanIds);
    if (!error && Array.isArray(data)) {
      for (const row of data) {
        if (row?.id) {
          map[row.id] = {
            avatar: normalizeGoogleAvatarUrl(row.avatar),
            display_name: row.display_name || null,
            email: null,
            username: row.username || null,
          };
        }
      }
    }
  } catch {}
  return map;
}

export async function cloudLoginOrLinkGoogleUser(params: {
  googleId: string;
  email: string;
  displayName: string;
  avatar?: string | null;
}): Promise<{ user: User; isNewUser: boolean; needsCredentialSetup: boolean }> {
  const cleanEmail = params.email.trim().toLowerCase();
  const googleId = params.googleId.trim();
  const fallbackName = params.displayName.trim() || cleanEmail.split('@')[0] || 'Google User';
  const incomingGoogleAvatar = normalizeGoogleAvatarUrl(params.avatar);

  const apiRes = await callAccountApi('google_login', {
    displayName: fallbackName,
    avatar: incomingGoogleAvatar,
  });
  if (apiRes.status === 200 && apiRes.data?.ok && apiRes.data?.profile?.id) {
    const prof = apiRes.data.profile;
    const importedUser = await invoke<User>('auth_import_user', {
      id: prof.id,
      username: prof.username || cleanEmail.split('@')[0] || 'google_user',
      email: apiRes.data.email || cleanEmail,
      passwordHash: apiRes.data.hasPassword ? 'SERVER_VERIFIED_HASH' : 'GOOGLE_OAUTH',
      salt: 'GOOGLE_OAUTH',
      displayName: prof.display_name || fallbackName,
      avatar: prof.avatar || incomingGoogleAvatar,
    });
    importedUser.two_factor_enabled = Boolean(apiRes.data.twoFactorEnabled);
    importedUser.two_factor_scope = apiRes.data.twoFactorScope || 'both';
    if (prof.bio) importedUser.bio = prof.bio;
    if (prof.thought) importedUser.thought = prof.thought;
    const needsCredentialSetup =
      !apiRes.data.hasPassword ||
      !isValidUsername(importedUser.username, importedUser.email) ||
      !isValidDisplayName(importedUser.display_name) ||
      !hasValidEmail(importedUser.email);
    return {
      user: importedUser,
      isNewUser: Boolean(apiRes.data.isNewUser),
      needsCredentialSetup,
    };
  }

  const client = getSupabaseClient();

  if (client && cleanEmail) {
    try {
      // 1. Lookup by google_id first, then by email (case-insensitive)
      let profile: any = null;
      if (googleId) {
        const { data: byGoogleId } = await client
          .from('spytify_profiles')
          .select('*')
          .eq('google_id', googleId)
          .maybeSingle();
        if (byGoogleId) profile = byGoogleId;
      }

      if (!profile) {
        const { data: byEmail } = await client
          .from('spytify_profiles')
          .select('*')
          .ilike('email', cleanEmail)
          .maybeSingle();
        if (byEmail) profile = byEmail;
      }

      if (profile) {
        const existingCustomAvatar =
          profile.avatar && typeof profile.avatar === 'string' && profile.avatar.trim().startsWith('data:image/')
            ? profile.avatar.trim()
            : null;
        const resolvedAvatar =
          existingCustomAvatar ||
          incomingGoogleAvatar ||
          normalizeGoogleAvatarUrl(profile.avatar) ||
          null;
        const resolvedDisplayName = profile.display_name || fallbackName;

        // Link google_id & backfill/refresh Google avatar (without overwriting custom uploaded data:image/ avatar)
        if ((!profile.google_id && googleId) || (resolvedAvatar && resolvedAvatar !== profile.avatar)) {
          await client
            .from('spytify_profiles')
            .update({
              google_id: profile.google_id || googleId || null,
              avatar: resolvedAvatar,
              updated_at: new Date().toISOString(),
            })
            .eq('id', profile.id);
        }

        const importedUser = await invoke<User>('auth_import_user', {
          id: profile.id,
          username: profile.username || cleanEmail.split('@')[0] || 'google_user',
          email: profile.email || cleanEmail,
          passwordHash: profile.password_hash || 'GOOGLE_OAUTH',
          salt: profile.salt || 'GOOGLE_OAUTH',
          displayName: resolvedDisplayName,
          avatar: resolvedAvatar,
        });

        if (profile.two_factor_enabled && profile.two_factor_secret) {
          const scope = profile.two_factor_scope || 'both';
          await invoke('auth_set_two_factor', {
            userId: profile.id,
            secret: profile.two_factor_secret,
            enabled: true,
            scope,
          }).catch(console.warn);
          importedUser.two_factor_enabled = true;
          importedUser.two_factor_secret = profile.two_factor_secret;
          importedUser.two_factor_scope = scope;
        }

        if (profile.bio) importedUser.bio = profile.bio;
        if (profile.thought) importedUser.thought = profile.thought;
        const hasRealPassword = isRealPasswordHash(profile.password_hash);
        const needsCredentialSetup =
          !hasRealPassword ||
          !isValidUsername(importedUser.username, importedUser.email) ||
          !isValidDisplayName(importedUser.display_name) ||
          !hasValidEmail(importedUser.email);
        return {
          user: importedUser,
          isNewUser: false,
          needsCredentialSetup,
        };
      }
    } catch (err) {
      console.warn('Supabase cloudLoginOrLinkGoogleUser lookup warning:', err);
    }
  }

  // 2. New Google user (or offline): create deterministic local user & sync to Supabase
  const user = await invoke<User>('auth_google_login', {
    googleId,
    email: cleanEmail,
    displayName: isOfficialSpytifyEmail(cleanEmail) ? OFFICIAL_SPYTIFY_DISPLAY_NAME : fallbackName,
    avatar: incomingGoogleAvatar,
  });

  if (client) {
    try {
      await cloudRegisterUser(user, cleanEmail, 'GOOGLE_OAUTH', 'GOOGLE_OAUTH', googleId);
    } catch (err) {
      console.warn('Could not sync new Google user to Supabase:', err);
    }
  }

  return { user, isNewUser: true, needsCredentialSetup: true };
}

/**
 * Updates username for a newly created Google OAuth2 user (checks uniqueness in Supabase + updates SQLite).
 */
export async function cloudUpdateGoogleUsername(user: User, rawUsername: string): Promise<User> {
  const cleanUsername = sanitizeUsernameInput(rawUsername);
  const usernameErr = validateUsername(cleanUsername, 'vi', user.email);
  if (usernameErr) {
    throw new Error(usernameErr);
  }

  const client = getSupabaseClient();
  if (client) {
    const { data: existing } = await client
      .from('spytify_profiles')
      .select('id')
      .ilike('username', cleanUsername)
      .neq('id', user.id)
      .limit(1)
      .maybeSingle();

    if (existing) {
      throw new Error('Username này đã có người sử dụng. Vui lòng chọn tên khác.');
    }

    const { error } = await client
      .from('spytify_profiles')
      .update({ username: cleanUsername })
      .eq('id', user.id);

    if (error) {
      throw new Error(error.message || 'Không thể cập nhật username lên cloud');
    }
  }

  const updated = await invoke<User>('auth_import_user', {
    id: user.id,
    username: cleanUsername,
    email: user.email || null,
    passwordHash: 'GOOGLE_OAUTH',
    salt: 'GOOGLE_OAUTH',
    displayName: user.display_name || cleanUsername,
    avatar: user.avatar || null,
  });

  return { ...user, ...updated, username: cleanUsername };
}

/**
 * Completes mandatory Username + Password setup on Supabase Cloud & returns updated User.
 */
export async function cloudSetupUsernameAndPassword(
  user: User,
  rawUsername: string,
  newPasswordHash: string,
  newSalt: string,
  displayName?: string | null,
  newPasswordPlain?: string
): Promise<User> {
  const cleanUsername = sanitizeUsernameInput(rawUsername);
  const usernameErr = validateUsername(cleanUsername, 'vi', user.email);
  if (usernameErr) {
    throw new Error(usernameErr);
  }
  const resolvedDisplayName = (displayName ?? user.display_name ?? cleanUsername).trim() || cleanUsername;

  const apiRes = await callAccountApi('setup_credentials', {
    userId: user.id,
    newUsername: cleanUsername,
    displayName: resolvedDisplayName,
    newPassword: newPasswordPlain || undefined,
    newPasswordHash,
    newSalt,
  });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (typeof apiRes.data?.token === 'string' && apiRes.data.token.trim()) {
      saveSpytifyApiToken(apiRes.data.token);
    }
    return { ...user, username: cleanUsername, display_name: resolvedDisplayName };
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    throw new Error(apiRes.data?.error || 'Không thể lưu Username & Mật khẩu lên Cloud.');
  }

  const client = getSupabaseClient();
  if (client) {
    const { data: existing } = await client
      .from('spytify_profiles')
      .select('id, password_hash')
      .ilike('username', cleanUsername)
      .neq('id', user.id)
      .limit(1)
      .maybeSingle();

    if (existing) {
      if (!isRealPasswordHash(existing.password_hash)) {
        try {
          await client.from('spytify_profiles').delete().eq('id', existing.id);
        } catch {}
      } else {
        throw new Error('Username này đã có người sử dụng. Vui lòng chọn tên khác.');
      }
    }

    const { error } = await client
      .from('spytify_profiles')
      .upsert(
        {
          id: user.id,
          username: cleanUsername,
          display_name: resolvedDisplayName,
          email: user.email || null,
          password_hash: newPasswordHash,
          salt: newSalt,
          avatar: user.avatar || null,
          updated_at: new Date().toISOString(),
        },
        { onConflict: 'id' }
      );
    if (error) {
      throw new Error(error.message || 'Không thể lưu Username & Mật khẩu lên Cloud.');
    }
  }

  return { ...user, username: cleanUsername, display_name: resolvedDisplayName };
}

/**
 * Updates username and display_name on Supabase Cloud for existing accounts repairing invalid handles/names.
 */
export async function cloudUpdateProfileIdentity(
  user: User,
  rawUsername: string,
  rawDisplayName: string
): Promise<User> {
  const cleanUsername = sanitizeUsernameInput(rawUsername);
  const usernameErr = validateUsername(cleanUsername, 'vi', user.email);
  if (usernameErr) {
    throw new Error(usernameErr);
  }
  const cleanDisplayName = rawDisplayName.trim();
  const displayNameErr = validateDisplayName(cleanDisplayName);
  if (displayNameErr) {
    throw new Error(displayNameErr);
  }

  const apiRes = await callAccountApi('update_profile', {
    userId: user.id,
    fields: {
      username: cleanUsername,
      display_name: cleanDisplayName,
    },
  });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return { ...user, username: cleanUsername, display_name: cleanDisplayName };
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    throw new Error(apiRes.data?.error || 'Không thể cập nhật thông tin hồ sơ lên Cloud.');
  }

  const client = getSupabaseClient();
  if (client) {
    const { data: existing } = await client
      .from('spytify_profiles')
      .select('id, password_hash')
      .ilike('username', cleanUsername)
      .neq('id', user.id)
      .limit(1)
      .maybeSingle();

    if (existing) {
      if (!isRealPasswordHash(existing.password_hash)) {
        try {
          await client.from('spytify_profiles').delete().eq('id', existing.id);
        } catch {}
      } else {
        throw new Error('Username này đã có người sử dụng. Vui lòng chọn tên khác.');
      }
    }

    const { error } = await client
      .from('spytify_profiles')
      .update({
        username: cleanUsername,
        display_name: cleanDisplayName,
        updated_at: new Date().toISOString(),
      })
      .eq('id', user.id);

    if (error) {
      throw new Error(error.message || 'Không thể cập nhật thông tin hồ sơ lên Cloud.');
    }
  }

  return { ...user, username: cleanUsername, display_name: cleanDisplayName };
}

/**
 * Links a verified Google account to an existing Username+Password account.
 */
export async function cloudLinkGoogleToExistingUser(
  user: User,
  googleProfile: { googleId: string; email: string; avatar?: string | null }
): Promise<User> {
  const cleanEmail = googleProfile.email.trim().toLowerCase();
  const customAvatar =
    user.avatar && typeof user.avatar === 'string' && user.avatar.trim().startsWith('data:image/')
      ? user.avatar.trim()
      : null;
  const resolvedAvatar =
    customAvatar ||
    normalizeGoogleAvatarUrl(googleProfile.avatar) ||
    normalizeGoogleAvatarUrl(user.avatar) ||
    null;
  const client = getSupabaseClient();

  if (client && cleanEmail) {
    const { data: other } = await client
      .from('spytify_profiles')
      .select('id, password_hash')
      .or(`email.ilike.${cleanEmail},google_id.eq.${googleProfile.googleId}`)
      .neq('id', user.id)
      .limit(1)
      .maybeSingle();

    if (other) {
      if (isRealPasswordHash(other.password_hash)) {
        throw new Error('Tài khoản Google này đã được liên kết với một tài khoản Spytify khác.');
      }
      await client.from('spytify_profiles').delete().eq('id', other.id);
    }

    const { error } = await client
      .from('spytify_profiles')
      .update({
        google_id: googleProfile.googleId,
        email: cleanEmail,
        avatar: resolvedAvatar,
        updated_at: new Date().toISOString(),
      })
      .eq('id', user.id);

    if (error) {
      throw new Error(error.message || 'Không thể liên kết Google trên Cloud.');
    }
  }

  return {
    ...user,
    email: cleanEmail,
    avatar: resolvedAvatar,
  };
}

/**
 * Checks whether an account has configured its Password and Google Link without exposing secrets.
 */
export async function cloudGetAccountSecurityStatus(userId: string): Promise<{
  hasPassword: boolean;
  hasGoogle: boolean;
  username?: string;
  displayName?: string | null;
  email?: string | null;
} | null> {
  if (!userId) return null;
  const apiRes = await callAccountApi('get_security_status', { userId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return {
      hasPassword: Boolean(apiRes.data.hasPassword),
      hasGoogle: Boolean(apiRes.data.hasGoogle),
      username: apiRes.data.username || undefined,
      displayName: apiRes.data.displayName || null,
      email: apiRes.data.email || null,
    };
  }
  if (apiRes.status !== 503 && apiRes.status !== 404) {
    return null;
  }

  const client = getSupabaseClient();
  if (!client) return null;
  try {
    const { data, error } = await client
      .from('spytify_profiles')
      .select('id, username, display_name, email, google_id, password_hash')
      .eq('id', userId)
      .maybeSingle();
    if (error || !data) return null;
    return {
      hasPassword: isRealPasswordHash(data.password_hash),
      hasGoogle: Boolean(data.google_id || data.email),
      username: data.username || undefined,
      displayName: data.display_name || null,
      email: data.email || null,
    };
  } catch {
    return null;
  }
}

const DELETED_ALBUMS_KEY_PREFIX = 'spytify_deleted_album_ids_';
const MAX_DELETED_ALBUMS_TOMBSTONES = 500;

function getDeletedAlbumsStorageKey(userId?: string | null): string {
  const cleanId = (userId || '').trim();
  return cleanId ? `${DELETED_ALBUMS_KEY_PREFIX}${cleanId}` : `${DELETED_ALBUMS_KEY_PREFIX}guest`;
}

function readDeletedAlbumIdsOrdered(userId?: string | null): string[] {
  try {
    if (typeof localStorage === 'undefined') return [];
    const raw = localStorage.getItem(getDeletedAlbumsStorageKey(userId));
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed.filter((id): id is string => typeof id === 'string' && id.trim().length > 0);
  } catch {
    return [];
  }
}

export function getDeletedAlbumIds(userId?: string | null): Set<string> {
  return new Set(readDeletedAlbumIdsOrdered(userId));
}

export function recordDeletedAlbumId(userId: string | null | undefined, albumId: string): void {
  const cleanAlbumId = (albumId || '').trim();
  if (!cleanAlbumId) return;
  try {
    if (typeof localStorage === 'undefined') return;
    const existing = readDeletedAlbumIdsOrdered(userId).filter(id => id !== cleanAlbumId);
    existing.push(cleanAlbumId);
    const trimmed =
      existing.length > MAX_DELETED_ALBUMS_TOMBSTONES
        ? existing.slice(existing.length - MAX_DELETED_ALBUMS_TOMBSTONES)
        : existing;
    localStorage.setItem(getDeletedAlbumsStorageKey(userId), JSON.stringify(trimmed));
  } catch {}
}

export function clearDeletedAlbumId(userId: string | null | undefined, albumId: string): void {
  const cleanAlbumId = (albumId || '').trim();
  if (!cleanAlbumId) return;
  try {
    if (typeof localStorage === 'undefined') return;
    const filtered = readDeletedAlbumIdsOrdered(userId).filter(id => id !== cleanAlbumId);
    localStorage.setItem(getDeletedAlbumsStorageKey(userId), JSON.stringify(filtered));
  } catch {}
}

const SYNCED_ALBUMS_KEY_PREFIX = 'spytify_synced_album_ids_';
const MAX_SYNCED_ALBUMS_TRACKED = 1000;

function getSyncedAlbumsStorageKey(userId?: string | null): string {
  const cleanId = (userId || '').trim();
  return cleanId ? `${SYNCED_ALBUMS_KEY_PREFIX}${cleanId}` : `${SYNCED_ALBUMS_KEY_PREFIX}guest`;
}

function readSyncedAlbumIdsOrdered(userId?: string | null): string[] {
  try {
    if (typeof localStorage === 'undefined') return [];
    const raw = localStorage.getItem(getSyncedAlbumsStorageKey(userId));
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed.filter((id): id is string => typeof id === 'string' && id.trim().length > 0);
  } catch {
    return [];
  }
}

export function getSyncedAlbumIds(userId?: string | null): Set<string> {
  return new Set(readSyncedAlbumIdsOrdered(userId));
}

export function markAlbumsAsCloudSynced(
  userId: string | null | undefined,
  albumIds: string[]
): void {
  const cleanIds = Array.from(
    new Set((albumIds || []).map(id => (id || '').trim()).filter(Boolean))
  );
  if (cleanIds.length === 0) return;
  try {
    if (typeof localStorage === 'undefined') return;
    const addSet = new Set(cleanIds);
    const merged = readSyncedAlbumIdsOrdered(userId).filter(id => !addSet.has(id));
    merged.push(...cleanIds);
    const trimmed =
      merged.length > MAX_SYNCED_ALBUMS_TRACKED
        ? merged.slice(merged.length - MAX_SYNCED_ALBUMS_TRACKED)
        : merged;
    localStorage.setItem(getSyncedAlbumsStorageKey(userId), JSON.stringify(trimmed));
  } catch {}
}

export function removeSyncedAlbumIds(
  userId: string | null | undefined,
  albumIds: string[]
): void {
  const removeSet = new Set((albumIds || []).map(id => (id || '').trim()).filter(Boolean));
  if (removeSet.size === 0) return;
  try {
    if (typeof localStorage === 'undefined') return;
    const filtered = readSyncedAlbumIdsOrdered(userId).filter(id => !removeSet.has(id));
    localStorage.setItem(getSyncedAlbumsStorageKey(userId), JSON.stringify(filtered));
  } catch {}
}

export function mergeCloudAlbumsWithLocal(
  userId: string | null | undefined,
  localAlbums: UserAlbum[],
  cloudAlbums: UserAlbum[],
  options?: { cloudAlbumsAuthoritative?: boolean }
): UserAlbum[] {
  const deletedIds = getDeletedAlbumIds(userId);
  const filteredLocal = (localAlbums || []).filter(album => album && !deletedIds.has(album.id));

  let resolvedLocal = filteredLocal;
  if (options?.cloudAlbumsAuthoritative) {
    const cloudIds = new Set(
      (cloudAlbums || []).map(album => album?.id).filter((id): id is string => Boolean(id))
    );
    const knownSyncedIds = getSyncedAlbumIds(userId);
    const remotelyDeletedIds: string[] = [];

    resolvedLocal = filteredLocal.filter(album => {
      const wasDeletedOnAnotherDevice = !cloudIds.has(album.id) && knownSyncedIds.has(album.id);
      if (wasDeletedOnAnotherDevice) {
        remotelyDeletedIds.push(album.id);
        return false;
      }
      return true;
    });

    for (const id of remotelyDeletedIds) {
      recordDeletedAlbumId(userId, id);
    }
    if (remotelyDeletedIds.length > 0) {
      removeSyncedAlbumIds(userId, remotelyDeletedIds);
    }

    markAlbumsAsCloudSynced(
      userId,
      Array.from(cloudIds).filter(id => !deletedIds.has(id))
    );
  }

  const existingIds = new Set(resolvedLocal.map(album => album.id));
  const filteredCloud = (cloudAlbums || []).filter(
    album => album && !deletedIds.has(album.id) && !existingIds.has(album.id)
  );
  return [...resolvedLocal, ...filteredCloud];
}

const albumSyncQueueByUser = new Map<string, Promise<unknown>>();

function enqueueAlbumSyncOp<T>(userId: string, op: () => Promise<T>): Promise<T> {
  const key = (userId || '').trim() || 'guest';
  const prev = albumSyncQueueByUser.get(key) || Promise.resolve();
  const next = prev.then(() => op(), () => op());
  albumSyncQueueByUser.set(
    key,
    next.catch(() => {})
  );
  return next;
}

export async function deleteCloudAlbums(userId: string, albumIds: string[]): Promise<boolean> {
  const uniqueIds = Array.from(
    new Set((albumIds || []).map(id => (id || '').trim()).filter(Boolean))
  );
  if (uniqueIds.length === 0) return true;

  for (const id of uniqueIds) {
    recordDeletedAlbumId(userId, id);
  }
  removeSyncedAlbumIds(userId, uniqueIds);

  const client = getSupabaseClient();
  if (!client || !userId) return false;

  return enqueueAlbumSyncOp(userId, async () => {
    try {
      const apiRes = await callLibraryApi('delete_albums', { albumIds: uniqueIds });
      if (apiRes.status === 200 && apiRes.data?.ok) {
        return true;
      }
      if (apiRes.status !== 503 && apiRes.status !== 404) {
        return false;
      }

      const { error } = await client
        .from('spytify_albums')
        .delete()
        .eq('user_id', userId)
        .in('id', uniqueIds);
      if (error) {
        console.warn('[CloudSync] Failed to delete albums from Supabase:', error.message);
        return false;
      }
      return true;
    } catch (err) {
      console.warn('[CloudSync] Error deleting albums from Supabase:', err);
      return false;
    }
  });
}

export async function deleteCloudAlbum(userId: string, albumId: string): Promise<boolean> {
  return deleteCloudAlbums(userId, [albumId]);
}

/**
 * Pushes local data (albums, favorites, history, avatar, settings) to Supabase Cloud
 */
export async function cloudSyncPush(userId: string, data: Partial<CloudUserData>): Promise<boolean> {
  const client = getSupabaseClient();
  if (!client || !userId) return false;

  try {
    let resolvedAvatar = data.avatar;
    if (typeof resolvedAvatar === 'string' && resolvedAvatar.startsWith('data:image/')) {
      const r2AvatarUrl = await uploadImageToR2('avatars', userId, resolvedAvatar);
      if (r2AvatarUrl) resolvedAvatar = r2AvatarUrl;
    }

    let resolvedBanner = data.banner;
    if (typeof resolvedBanner === 'string' && resolvedBanner.startsWith('data:image/')) {
      const r2BannerUrl = await uploadImageToR2('banners', userId, resolvedBanner);
      if (r2BannerUrl) resolvedBanner = r2BannerUrl;
    }

    // 1. Sync User Profile / Settings
    const profilePayload: Record<string, any> = {
      id: userId,
      updated_at: new Date().toISOString(),
    };
    if (data.username) profilePayload.username = data.username;
    if (data.displayName) profilePayload.display_name = data.displayName;
    if (data.email) profilePayload.email = data.email;
    if (resolvedAvatar !== undefined) profilePayload.avatar = resolvedAvatar;
    if (resolvedBanner !== undefined) profilePayload.banner = resolvedBanner;
    if (data.bannerColor !== undefined) profilePayload.banner_color = data.bannerColor;
    if (data.bio !== undefined) profilePayload.bio = data.bio;
    if (data.thought !== undefined) profilePayload.thought = data.thought;
    if (data.accentColor) profilePayload.accent_color = data.accentColor;
    if (data.themeMode) profilePayload.theme_mode = data.themeMode;

    if (Object.keys(profilePayload).length > 2) {
      let upsertError: any = null;
      const apiFields: Record<string, any> = {};
      if (data.username) apiFields.username = data.username;
      if (data.displayName) apiFields.display_name = data.displayName;
      if (resolvedAvatar !== undefined) apiFields.avatar = resolvedAvatar;
      if (resolvedBanner !== undefined) apiFields.banner = resolvedBanner;
      if (data.bannerColor !== undefined) apiFields.banner_color = data.bannerColor;
      if (data.bio !== undefined) apiFields.bio = data.bio;
      if (data.thought !== undefined) apiFields.thought = data.thought;
      if (data.accentColor) apiFields.accent_color = data.accentColor;
      if (data.themeMode) apiFields.theme_mode = data.themeMode;

      const apiRes =
        Object.keys(apiFields).length > 0
          ? await callAccountApi('update_profile', { userId, fields: apiFields })
          : { status: 503, data: null };

      if (apiRes.status === 200 && apiRes.data?.ok) {
        upsertError = null;
      } else if (apiRes.status !== 503 && apiRes.status !== 404) {
        upsertError = new Error(apiRes.data?.error || 'Failed to update profile');
      } else {
        let { error } = await client.from('spytify_profiles').upsert(profilePayload, { onConflict: 'id' });
        if (error && isMissingBannerColumnError(error)) {
          const fallbackPayload = { ...profilePayload };
          delete fallbackPayload.banner;
          delete fallbackPayload.banner_color;
          if (Object.keys(fallbackPayload).length > 2) {
            ({ error } = await client.from('spytify_profiles').upsert(fallbackPayload, { onConflict: 'id' }));
          } else {
            error = null;
          }
        }
        if (error) {
          upsertError = error;
          if (data.username) {
            const updatePayload = { ...profilePayload };
            let { error: updateErr } = await client
              .from('spytify_profiles')
              .update(updatePayload)
              .ilike('username', data.username);
            if (updateErr && isMissingBannerColumnError(updateErr)) {
              delete updatePayload.banner;
              delete updatePayload.banner_color;
              if (Object.keys(updatePayload).length > 2) {
                ({ error: updateErr } = await client
                  .from('spytify_profiles')
                  .update(updatePayload)
                  .ilike('username', data.username));
              } else {
                updateErr = null;
              }
            }
            if (!updateErr) upsertError = null;
          }
        }
      }
      if (upsertError) throw upsertError;

      // Phát broadcast cập nhật profile/avatar/banner ngay lập tức đến toàn bộ mạng lưới đang online
      if (data.avatar !== undefined || data.banner !== undefined || data.bannerColor !== undefined || data.displayName || data.bio !== undefined || data.thought !== undefined) {
        try {
          const socialCh = client.channel('spytify_global_social');
          socialCh.send({
            type: 'broadcast',
            event: 'user_presence',
            payload: {
              id: userId,
              username: data.username,
              display_name: data.displayName,
              avatar:
                typeof resolvedAvatar === 'string' && resolvedAvatar.startsWith('data:')
                  ? undefined
                  : resolvedAvatar,
              banner:
                typeof resolvedBanner === 'string' && resolvedBanner.startsWith('data:')
                  ? undefined
                  : resolvedBanner,
              banner_color: data.bannerColor,
              bio: data.bio,
              thought: data.thought,
            },
          });
        } catch {}
      }
    }

    // 2. Sync Albums (serialized per user; purge deleted tombstones first, then upsert active albums)
    if (data.albums) {
      await enqueueAlbumSyncOp(userId, async () => {
        const deletedIds = getDeletedAlbumIds(userId);
        const activeAlbums = data.albums!.filter(a => a && !deletedIds.has(a.id));

        const libRes = await callLibraryApi('sync_albums', {
          deletedIds: Array.from(deletedIds),
          albums: activeAlbums.map(a => ({
            id: a.id,
            title: a.title,
            description: a.description || '',
            tracks: a.tracks,
          })),
        });
        if (libRes.status === 200 && libRes.data?.ok) {
          markAlbumsAsCloudSynced(userId, activeAlbums.map(a => a.id));
          return;
        }
        if (libRes.status !== 503 && libRes.status !== 404) {
          return;
        }

        if (deletedIds.size > 0) {
          try {
            await client
              .from('spytify_albums')
              .delete()
              .eq('user_id', userId)
              .in('id', Array.from(deletedIds));
          } catch {}
        }

        const albumRows = activeAlbums.map(a => ({
          id: a.id,
          user_id: userId,
          title: a.title,
          description: a.description || '',
          tracks: a.tracks,
          updated_at: new Date().toISOString(),
        }));

        if (albumRows.length > 0) {
          const { error: upsertAlbumsError } = await client
            .from('spytify_albums')
            .upsert(albumRows, { onConflict: 'id' });
          if (!upsertAlbumsError) {
            markAlbumsAsCloudSynced(
              userId,
              activeAlbums.map(a => a.id)
            );
          }
        }
      });
    }

    // 3. Sync Favorites
    if (data.favorites) {
      const libFavRes = await callLibraryApi('sync_favorites', {
        favorites: data.favorites,
      });
      if (libFavRes.status === 503 || libFavRes.status === 404) {
        const favRows = data.favorites.map(t => ({
          id: `${userId}_${t.id}`,
          user_id: userId,
          track_id: t.id,
          track_json: t,
          updated_at: new Date().toISOString(),
        }));

        if (favRows.length > 0) {
          await client.from('spytify_favorites').upsert(favRows, { onConflict: 'id' });
        }
      }
    }

    // 4. Sync History (Top 30 most recent tracks with cover_art & path_or_url)
    if (data.history && data.history.length > 0) {
      const topHist = data.history.slice(0, 30);
      const libHistRes = await callLibraryApi('sync_history', {
        history: topHist,
      });
      if (libHistRes.status === 503 || libHistRes.status === 404) {
        const histRows = topHist.map((h, i) => {
          let coverArt = (h as any).cover_art || null;
          let pathOrUrl = h.path_or_url || h.track_id;
          let fullTrack: any = null;

          if (h.track_json) {
            try {
              fullTrack = typeof h.track_json === 'string' ? JSON.parse(h.track_json) : h.track_json;
              coverArt = coverArt || fullTrack.cover_art;
              pathOrUrl = pathOrUrl || fullTrack.path_or_url;
            } catch {}
          }

          return {
            id: `${userId}_hist_${h.track_id}_${i}`,
            user_id: userId,
            track_id: h.track_id,
            track_title: h.track_title,
            artist: h.artist,
            source: h.source,
            duration_secs: h.duration_secs,
            path_or_url: pathOrUrl,
            cover_art: coverArt,
            track_json: fullTrack || h.track_json,
            listened_at: h.listened_at || new Date().toISOString(),
          };
        });

        if (histRows.length > 0) {
          await client.from('spytify_history').upsert(histRows, { onConflict: 'id' });
        }
      }
    }

    return true;
  } catch (err) {
    console.error('Supabase cloud push failed:', err);
    return false;
  }
}

/**
 * Pulls all user data (albums, favorites, history, avatar, settings) from Supabase Cloud
 */
export async function cloudSyncPull(userId: string): Promise<CloudUserData | null> {
  const client = getSupabaseClient();
  if (!client || !userId) return null;

  try {
    const [profileRes, libRes] = await Promise.all([
      client.from('spytify_profiles').select(PUBLIC_PROFILE_SELECT_COLS).eq('id', userId).maybeSingle(),
      callLibraryApi('pull_library'),
    ]);

    let albumsData: any[] | null = null;
    let albumsLoadedFromCloud = false;
    let favsData: any[] | null = null;
    let histData: any[] | null = null;

    if (libRes.status === 200 && libRes.data?.ok) {
      albumsData = Array.isArray(libRes.data.albums) ? libRes.data.albums : [];
      albumsLoadedFromCloud = Boolean(libRes.data.albumsLoaded);
      favsData = Array.isArray(libRes.data.favorites) ? libRes.data.favorites : [];
      histData = Array.isArray(libRes.data.history) ? libRes.data.history : [];
    } else if (libRes.status === 503 || libRes.status === 404) {
      const [albumsRes, favsRes, histRes] = await Promise.all([
        client.from('spytify_albums').select('*').eq('user_id', userId),
        client.from('spytify_favorites').select('*').eq('user_id', userId),
        client.from('spytify_history').select('*').eq('user_id', userId).order('listened_at', { ascending: false }).limit(30),
      ]);
      albumsData = albumsRes.data;
      albumsLoadedFromCloud = !albumsRes.error && Array.isArray(albumsRes.data);
      favsData = favsRes.data;
      histData = histRes.data;
    }

    const result: CloudUserData = {
      albums: [],
      albumsLoadedFromCloud,
      favorites: [],
      history: [],
    };

    if (profileRes.data) {
      result.displayName = profileRes.data.display_name || undefined;
      result.avatar = profileRes.data.avatar || undefined;
      result.banner = profileRes.data.banner ?? undefined;
      result.bannerColor = profileRes.data.banner_color ?? undefined;
      result.bio = profileRes.data.bio ?? undefined;
      result.thought = profileRes.data.thought ?? undefined;
      result.accentColor = profileRes.data.accent_color || undefined;
      result.themeMode = profileRes.data.theme_mode || undefined;
      result.language = profileRes.data.language || undefined;
    }

    if (albumsData) {
      const deletedIds = getDeletedAlbumIds(userId);
      const staleDeletedIds: string[] = [];
      const activeRows: any[] = [];

      for (const row of albumsData) {
        if (row?.id && deletedIds.has(row.id)) {
          staleDeletedIds.push(row.id);
        } else if (row) {
          activeRows.push(row);
        }
      }

      if (staleDeletedIds.length > 0) {
        callLibraryApi('delete_albums', { albumIds: staleDeletedIds })
          .then((res) => {
            if (res.status === 503 || res.status === 404) {
              return client
                .from('spytify_albums')
                .delete()
                .eq('user_id', userId)
                .in('id', staleDeletedIds);
            }
            return undefined;
          })
          .catch(() => {});
      }

      result.albums = activeRows.map((row: any) => ({
        id: row.id,
        title: row.title,
        description: row.description || '',
        tracks: row.tracks || [],
        created_at: row.created_at || new Date().toISOString(),
      }));
    }

    if (favsData) {
      result.favorites = favsData.map((row: any) => row.track_json as Track).filter(Boolean);
    }

    if (histData) {
      result.history = histData.map((row: any) => ({
        id: row.id,
        user_id: row.user_id,
        track_id: row.track_id,
        track_title: row.track_title,
        artist: row.artist,
        source: row.source,
        duration_secs: row.duration_secs,
        path_or_url: row.path_or_url,
        cover_art: row.cover_art,
        track_json: row.track_json ? (typeof row.track_json === 'string' ? row.track_json : JSON.stringify(row.track_json)) : undefined,
        listened_at: row.listened_at,
      }));
    }

    return result;
  } catch (err) {
    console.error('Supabase cloud pull failed:', err);
    return null;
  }
}

/**
 * Lightweight pull of only a member's albums and favorites (no profile avatars/banners or history)
 * for Listen Along / auto-advance queue lookups.
 */
export async function fetchCloudMemberMusicLists(
  userId: string
): Promise<{ albums: UserAlbum[]; favorites: Track[] } | null> {
  const client = getSupabaseClient();
  if (!client || !userId) return null;

  try {
    const apiRes = await callLibraryApi('fetch_member_lists', { targetUserId: userId });
    let rawAlbums: any[] = [];
    let rawFavs: any[] = [];

    if (apiRes.status === 200 && apiRes.data?.ok) {
      rawAlbums = Array.isArray(apiRes.data.albums) ? apiRes.data.albums : [];
      rawFavs = Array.isArray(apiRes.data.favorites) ? apiRes.data.favorites : [];
    } else if (apiRes.status === 503 || apiRes.status === 404) {
      const [albumsRes, favsRes] = await Promise.all([
        client.from('spytify_albums').select('id, title, description, tracks, created_at').eq('user_id', userId),
        client.from('spytify_favorites').select('track_json').eq('user_id', userId),
      ]);

      if (albumsRes.error && favsRes.error) {
        return null;
      }
      rawAlbums = albumsRes.data || [];
      rawFavs = favsRes.data || [];
    } else {
      return null;
    }

    const deletedIds = getDeletedAlbumIds(userId);
    const albums: UserAlbum[] = rawAlbums
      .filter((row: any) => row && (!row.id || !deletedIds.has(row.id)))
      .map((row: any) => ({
        id: row.id,
        title: row.title,
        description: row.description || '',
        tracks: row.tracks || [],
        created_at: row.created_at || new Date().toISOString(),
      }));

    const favorites: Track[] = rawFavs
      .map((row: any) => row.track_json as Track)
      .filter(Boolean);

    return { albums, favorites };
  } catch (err) {
    console.warn('Lightweight member music list fetch failed:', err);
    return null;
  }
}

export const MAX_CHAT_MESSAGES_LIMIT = 80;

export interface CloudDirectMessageRow {
  id: string;
  room_id: string;
  sender_id: string;
  receiver_id: string;
  sender_username: string;
  sender_display_name: string;
  sender_avatar?: string | null;
  content: string;
  track_embed?: Track | null;
  image_url?: string | null;
  file_attachment?: CommunityFileAttachment | null;
  reply_to?: MessageReplyRef | null;
  reactions?: Record<string, string[]>;
  album_embed?: SharedAlbumEmbed | null;
  pinned?: boolean;
  pinned_by?: string | null;
  pinned_at?: string | null;
  edited?: boolean;
  edit_history?: MessageEditHistoryEntry[];
  created_at: string;
  sent_at?: string;
}

const SERVER_CHAT_ROOM_PREFIX = 'spytify_srv_chat_';

function getServerIdFromChatRoom(roomId: string): string | null {
  if (!roomId.startsWith(SERVER_CHAT_ROOM_PREFIX)) return null;
  const serverId = roomId.slice(SERVER_CHAT_ROOM_PREFIX.length);
  return serverId || null;
}

function encodeCloudMessageContent(msg: CloudDirectMessageRow): string {
  return encodeMessageEnvelope({
    content: msg.content,
    file_attachment: msg.file_attachment,
    reply_to: msg.reply_to,
    reactions: msg.reactions,
    album_embed: msg.album_embed,
  });
}

function decodeCloudMessage(row: CloudDirectMessageRow): CloudDirectMessageRow {
  return sanitizeCloudMessageRow(row);
}

function mapCommunityRowToDirectRow(row: any, roomId: string): CloudDirectMessageRow {
  return sanitizeCloudMessageRow({
    id: row?.id,
    room_id: roomId,
    sender_id: row?.sender_id,
    receiver_id: row?.channel_id,
    sender_username: row?.sender_username || 'operative',
    sender_display_name: row?.sender_display_name || row?.sender_username || 'Operative',
    sender_avatar: row?.sender_avatar || null,
    content: row?.content,
    track_embed: row?.track_embed || null,
    image_url: row?.image_url || null,
    file_attachment: row?.file_attachment || null,
    created_at: row?.created_at || '',
    sent_at: row?.sent_at || undefined,
  });
}

/**
 * Fetches up to the latest 80 direct messages for a 1-on-1 room from Supabase Cloud (if table exists)
 */
export async function fetchCloudDirectMessages(roomId: string): Promise<CloudDirectMessageRow[]> {
  if (!roomId) return [];
  const serverId = getServerIdFromChatRoom(roomId);
  const apiRes = await callCommunityApi('fetch_messages', { roomId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (serverId) {
      const commRows = (apiRes.data.communityRows || []).map((r: any) => mapCommunityRowToDirectRow(r, roomId));
      if (commRows.length > 0) {
        return commRows
          .sort((a: CloudDirectMessageRow, b: CloudDirectMessageRow) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
          .slice(-MAX_CHAT_MESSAGES_LIMIT);
      }
      const legRows = ((apiRes.data.legacyRows || []) as CloudDirectMessageRow[]).map(decodeCloudMessage);
      return legRows
        .sort((a, b) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
        .slice(-MAX_CHAT_MESSAGES_LIMIT);
    }
    return ((apiRes.data.legacyRows || []) as CloudDirectMessageRow[]).map(decodeCloudMessage).reverse();
  }
  if (apiRes.status === 401 || apiRes.status === 403) return [];

  const client = getSupabaseClient();
  if (!client) return [];
  try {
    const serverId = getServerIdFromChatRoom(roomId);
    if (!serverId) {
      const { data: legacyData, error: legacyError } = await client
        .from('spytify_direct_messages')
        .select('id, room_id, sender_id, receiver_id, sender_username, sender_display_name, content, track_embed, image_url, created_at, sent_at')
        .eq('room_id', roomId)
        .order('sent_at', { ascending: false })
        .limit(MAX_CHAT_MESSAGES_LIMIT);
      if (legacyError) {
        console.warn('Direct chat history fetch failed:', legacyError);
      }
      return ((legacyData || []) as CloudDirectMessageRow[]).map(decodeCloudMessage).reverse();
    }

    const { data: communityData, error: communityError } = await client
      .from('spytify_community_messages')
      .select('id, server_id, channel_id, sender_id, sender_username, sender_display_name, content, track_embed, image_url, file_attachment, created_at, sent_at')
      .eq('server_id', serverId)
      .order('sent_at', { ascending: false })
      .limit(MAX_CHAT_MESSAGES_LIMIT);
    if (communityError) {
      console.warn('Community cloud chat history fetch failed; falling back to legacy messages:', communityError);
    }

    const communityRows = (communityData || []).map((row: any) => mapCommunityRowToDirectRow(row, roomId));
    if (!communityError && communityRows.length > 0) {
      return communityRows
        .sort((a, b) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
        .slice(-MAX_CHAT_MESSAGES_LIMIT);
    }

    const { data: legacyData, error: legacyError } = await client
      .from('spytify_direct_messages')
      .select('id, room_id, sender_id, receiver_id, sender_username, sender_display_name, content, track_embed, image_url, created_at, sent_at')
      .eq('room_id', roomId)
      .order('sent_at', { ascending: false })
      .limit(MAX_CHAT_MESSAGES_LIMIT);
    if (legacyError) {
      console.warn('Legacy cloud chat history fetch failed:', legacyError);
    }
    const legacyRows = ((legacyData || []) as CloudDirectMessageRow[]).map(decodeCloudMessage);

    const mergedById = new Map<string, CloudDirectMessageRow>();
    legacyRows.forEach(row => mergedById.set(row.id, row));
    communityRows.forEach(row => mergedById.set(row.id, row));

    return Array.from(mergedById.values())
      .sort((a, b) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
      .slice(-MAX_CHAT_MESSAGES_LIMIT);
  } catch {
    return [];
  }
}

/**
 * Authoritative cloud fetch distinguishing network/query failure (`ok: false`)
 * from an empty cloud history (`ok: true, rows: []`), so local caches can
 * reconcile 1-way with Supabase without zombie resurrection.
 */
export async function fetchCloudDirectMessagesAuthoritative(
  roomId: string
): Promise<{ ok: boolean; rows: CloudDirectMessageRow[] }> {
  if (!roomId) return { ok: false, rows: [] };
  const serverId = getServerIdFromChatRoom(roomId);
  const apiRes = await callCommunityApi('fetch_messages', { roomId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (serverId) {
      const commRows = (apiRes.data.communityRows || []).map((r: any) => mapCommunityRowToDirectRow(r, roomId));
      if (commRows.length > 0) {
        const rows = commRows
          .sort((a: CloudDirectMessageRow, b: CloudDirectMessageRow) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
          .slice(-MAX_CHAT_MESSAGES_LIMIT);
        return { ok: true, rows };
      }
      const legRows = ((apiRes.data.legacyRows || []) as CloudDirectMessageRow[]).map(decodeCloudMessage);
      return {
        ok: true,
        rows: legRows
          .sort((a, b) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
          .slice(-MAX_CHAT_MESSAGES_LIMIT),
      };
    }
    return {
      ok: true,
      rows: ((apiRes.data.legacyRows || []) as CloudDirectMessageRow[]).map(decodeCloudMessage).reverse(),
    };
  }
  if (apiRes.status === 401 || apiRes.status === 403) return { ok: false, rows: [] };

  const client = getSupabaseClient();
  if (!client) return { ok: false, rows: [] };
  try {
    const serverId = getServerIdFromChatRoom(roomId);
    if (!serverId) {
      const { data: legacyData, error: legacyError } = await client
        .from('spytify_direct_messages')
        .select('id, room_id, sender_id, receiver_id, sender_username, sender_display_name, content, track_embed, image_url, created_at, sent_at')
        .eq('room_id', roomId)
        .order('sent_at', { ascending: false })
        .limit(MAX_CHAT_MESSAGES_LIMIT);
      if (legacyError) {
        console.warn('Authoritative DM fetch failed:', legacyError);
        return { ok: false, rows: [] };
      }
      const legacyRows = ((legacyData || []) as CloudDirectMessageRow[]).map(decodeCloudMessage);
      return { ok: true, rows: legacyRows.reverse() };
    }

    const { data: communityData, error: communityError } = await client
      .from('spytify_community_messages')
      .select('id, server_id, channel_id, sender_id, sender_username, sender_display_name, content, track_embed, image_url, file_attachment, created_at, sent_at')
      .eq('server_id', serverId)
      .order('sent_at', { ascending: false })
      .limit(MAX_CHAT_MESSAGES_LIMIT);

    const communityRows = (communityData || []).map((row: any) => mapCommunityRowToDirectRow(row, roomId));
    if (!communityError && communityRows.length > 0) {
      const rows = communityRows
        .sort((a, b) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
        .slice(-MAX_CHAT_MESSAGES_LIMIT);
      return { ok: true, rows };
    }

    const { data: legacyData, error: legacyError } = await client
      .from('spytify_direct_messages')
      .select('id, room_id, sender_id, receiver_id, sender_username, sender_display_name, content, track_embed, image_url, created_at, sent_at')
      .eq('room_id', roomId)
      .order('sent_at', { ascending: false })
      .limit(MAX_CHAT_MESSAGES_LIMIT);

    if (legacyError && communityError) {
      console.warn('Authoritative server chat fetch failed:', legacyError, communityError);
      return { ok: false, rows: [] };
    }

    const legacyRows = ((legacyData || []) as CloudDirectMessageRow[]).map(decodeCloudMessage);
    const mergedById = new Map<string, CloudDirectMessageRow>();
    legacyRows.forEach(row => mergedById.set(row.id, row));
    communityRows.forEach(row => mergedById.set(row.id, row));

    const rows = Array.from(mergedById.values())
      .sort((a, b) => Date.parse(a.sent_at || a.created_at) - Date.parse(b.sent_at || b.created_at))
      .slice(-MAX_CHAT_MESSAGES_LIMIT);
    return { ok: true, rows };
  } catch (err) {
    console.warn('Authoritative chat fetch exception:', err);
    return { ok: false, rows: [] };
  }
}

/**
 * Fetches distinct peer user IDs that `userId` has ever sent or received a 1-on-1 DM with,
 * so non-mutual DM threads stay visible in the sidebar across reloads and devices.
 */
export async function fetchCloudDmPartners(userId: string): Promise<string[]> {
  if (!userId) return [];
  const apiRes = await callCommunityApi('fetch_dm_partners', {});
  if (apiRes.status === 200 && apiRes.data?.ok && Array.isArray(apiRes.data.partnerIds)) {
    return apiRes.data.partnerIds;
  }
  const client = getSupabaseClient();
  if (!client) return [];
  try {
    const [incomingRes, outgoingRes] = await Promise.all([
      client
        .from('spytify_direct_messages')
        .select('sender_id')
        .eq('receiver_id', userId)
        .like('room_id', 'dm_%')
        .order('sent_at', { ascending: false })
        .limit(200),
      client
        .from('spytify_direct_messages')
        .select('receiver_id')
        .eq('sender_id', userId)
        .like('room_id', 'dm_%')
        .order('sent_at', { ascending: false })
        .limit(200),
    ]);
    const partnerIds = new Set<string>();
    (incomingRes.data || []).forEach((row: any) => {
      if (row?.sender_id && row.sender_id !== userId) {
        partnerIds.add(String(row.sender_id));
      }
    });
    (outgoingRes.data || []).forEach((row: any) => {
      if (row?.receiver_id && row.receiver_id !== userId) {
        partnerIds.add(String(row.receiver_id));
      }
    });
    return Array.from(partnerIds);
  } catch (err) {
    console.warn('Could not fetch cloud DM partners:', err);
    return [];
  }
}

/**
 * Fetches recent incoming 1-on-1 direct messages sent to receiverId so we can detect unread messages
 */
export async function fetchIncomingCloudDirectMessages(
  receiverId: string,
  since?: string
): Promise<CloudDirectMessageRow[]> {
  if (!receiverId) return [];
  const apiRes = await callCommunityApi('fetch_incoming_dms', { since });
  if (apiRes.status === 200 && apiRes.data?.ok && Array.isArray(apiRes.data.rows)) {
    const rows = apiRes.data.rows as CloudDirectMessageRow[];
    return (since ? rows : rows.reverse()).map(decodeCloudMessage);
  }
  const client = getSupabaseClient();
  if (!client) return [];
  try {
    let query = client
      .from('spytify_direct_messages')
      .select('id, room_id, sender_id, receiver_id, sender_username, sender_display_name, content, track_embed, created_at, sent_at')
      .eq('receiver_id', receiverId)
      .like('room_id', 'dm_%')
      .neq('sender_id', receiverId);
    if (since) {
      query = query.gt('sent_at', since).order('sent_at', { ascending: true });
    } else {
      query = query.order('sent_at', { ascending: false });
    }
    const { data, error } = await query.limit(MAX_CHAT_MESSAGES_LIMIT);
    if (error || !data) return [];
    const rows = data as CloudDirectMessageRow[];
    return (since ? rows : rows.reverse()).map(decodeCloudMessage);
  } catch {
    return [];
  }
}

/**
 * Saves a direct message to Supabase Cloud and prunes older messages beyond the latest 80 for that room
 */
export async function pushCloudDirectMessage(msg: CloudDirectMessageRow): Promise<void> {
  if (!msg.room_id) throw new Error('Phòng chat không hợp lệ.');
  const sentAt = msg.sent_at || new Date().toISOString();
  const encodedContent = encodeCloudMessageContent(msg);
  const apiRes = await callCommunityApi('send_message', {
    message: { ...msg, sender_avatar: null, sent_at: sentAt },
    encodedContent,
  });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return;
  }
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503 && apiRes.status !== 401) {
    throw new Error(apiRes.data?.error || 'Không gửi được tin nhắn lên máy chủ.');
  }

  const client = getSupabaseClient();
  if (!client) throw new Error('Chưa kết nối được Supabase.');
  try {
    const row = { ...msg };
    delete row.file_attachment;
    delete row.reply_to;
    delete row.reactions;
    delete row.album_embed;
    // TỐI ƯU HÓA EGRESS: Không lưu chuỗi Base64 avatar nặng vào từng tin nhắn.
    // Avatar luôn được lấy từ profile spytify_profiles theo sender_id.
    row.sender_avatar = null;

    let legacyResult = await client.from('spytify_direct_messages').upsert(
      {
        ...row,
        content: encodedContent,
        sent_at: sentAt,
      },
      { onConflict: 'id' }
    );
    if (legacyResult.error && Object.prototype.hasOwnProperty.call(msg, 'image_url')) {
      const withoutOptionalFields = { ...row };
      delete withoutOptionalFields.image_url;
      legacyResult = await client.from('spytify_direct_messages').upsert(
        {
          ...withoutOptionalFields,
          content: encodedContent,
          sent_at: sentAt,
        },
        { onConflict: 'id' }
      );
    }

    const serverId = getServerIdFromChatRoom(msg.room_id);
    let communityWriteSucceeded = false;
    let communityErrorMessage: string | null = null;
    if (serverId) {
      const { error } = await client.from('spytify_community_messages').upsert(
        {
          id: msg.id,
          server_id: serverId,
          channel_id: msg.receiver_id,
          sender_id: msg.sender_id,
          sender_username: msg.sender_username,
          sender_display_name: msg.sender_display_name,
          sender_avatar: null,
          content: encodedContent,
          track_embed: msg.track_embed || null,
          image_url: msg.image_url || null,
          file_attachment: msg.file_attachment || null,
          created_at: msg.created_at,
          sent_at: sentAt,
        },
        { onConflict: 'id' }
      );
      communityWriteSucceeded = !error;
      communityErrorMessage = error?.message || null;
    }

    if (legacyResult.error) {
      console.warn('Legacy cloud chat save failed:', legacyResult.error);
    }
    if (communityErrorMessage) {
      console.warn('Community cloud chat save failed:', communityErrorMessage);
    }
    if (legacyResult.error && !communityWriteSucceeded) {
      throw new Error(legacyResult.error.message);
    }

    if (!legacyResult.error) {
      const { data: oldRows } = await client
        .from('spytify_direct_messages')
        .select('id')
        .eq('room_id', msg.room_id)
        .order('sent_at', { ascending: false })
        .range(MAX_CHAT_MESSAGES_LIMIT, MAX_CHAT_MESSAGES_LIMIT + 100);

      if (oldRows && oldRows.length > 0) {
        const idsToDelete = oldRows.map((r: any) => r.id);
        await client.from('spytify_direct_messages').delete().in('id', idsToDelete);
      }
    }

    if (serverId && communityWriteSucceeded) {
      const { data: oldCommunityRows } = await client
        .from('spytify_community_messages')
        .select('id')
        .eq('server_id', serverId)
        .order('sent_at', { ascending: false })
        .range(MAX_CHAT_MESSAGES_LIMIT, MAX_CHAT_MESSAGES_LIMIT + 100);
      if (oldCommunityRows && oldCommunityRows.length > 0) {
        const idsToDelete = oldCommunityRows.map((r: any) => r.id);
        await client.from('spytify_community_messages').delete().in('id', idsToDelete);
      }
    }
  } catch (error) {
    throw error instanceof Error ? error : new Error('Không lưu được tin nhắn lên Supabase.');
  }
}

// ──────────────── CLOUD PROFILES & FOLLOW / FRIEND REQUEST SYNC ────────────────

function isMissingBannerColumnError(err: any): boolean {
  const msg = String(err?.message || err?.details || err?.hint || '').toLowerCase();
  const code = String(err?.code || '');
  return (code === '42703' || code === 'PGRST204' || msg.includes('column')) && msg.includes('banner');
}

export interface CloudPublicProfile {
  id: string;
  username: string;
  display_name: string;
  avatar: string | null;
  banner?: string | null;
  banner_color?: string | null;
  bio: string | null;
  thought?: string | null;
  updated_at?: string | null;
}

export interface CloudProfileUpdate extends CloudPublicProfile {
  updated_at: string;
}

export interface CloudProfileMedia {
  id: string;
  avatar: string | null;
  banner?: string | null;
  banner_color?: string | null;
  updated_at?: string | null;
}

/**
 * Fetches lightweight profile metadata without heavy avatar/banner blobs to keep cloud sync egress small.
 */
export async function fetchAllCloudProfiles(): Promise<CloudPublicProfile[]> {
  const client = getSupabaseClient();
  if (!client) return [];
  try {
    const primaryRes = await client
      .from('spytify_profiles')
      .select('id, username, display_name, banner_color, bio, thought, updated_at')
      .limit(500);
    let data: any[] | null = primaryRes.data;
    let error: any = primaryRes.error;
    if (error && isMissingBannerColumnError(error)) {
      const fallbackRes = await client
        .from('spytify_profiles')
        .select('id, username, display_name, bio, thought, updated_at')
        .limit(500);
      data = fallbackRes.data;
      error = fallbackRes.error;
    }
    if (error || !data) return [];
    return data.map((row: any) => ({
      id: row.id,
      username: row.username || 'operative',
      display_name: row.display_name || row.username || 'Operative',
      avatar: null,
      banner: undefined,
      banner_color: row.banner_color ?? null,
      bio: row.bio || null,
      thought: row.thought || null,
      updated_at: row.updated_at || null,
    }));
  } catch {
    return [];
  }
}

export async function fetchCloudProfileMediaByIds(userIds: string[]): Promise<CloudProfileMedia[]> {
  const client = getSupabaseClient();
  const ids = Array.from(new Set(userIds.filter(id => id && !id.startsWith('usr_custom_') && id !== 'usr_me')));
  if (!client || ids.length === 0) return [];

  const results: CloudProfileMedia[] = [];
  for (let i = 0; i < ids.length; i += 50) {
    const chunk = ids.slice(i, i + 50);
    const primaryRes = await client
      .from('spytify_profiles')
      .select('id, avatar, banner, banner_color, updated_at')
      .in('id', chunk);
    let data: any[] | null = primaryRes.data;
    let error: any = primaryRes.error;
    if (error && isMissingBannerColumnError(error)) {
      const fallbackRes = await client
        .from('spytify_profiles')
        .select('id, avatar, updated_at')
        .in('id', chunk);
      data = fallbackRes.data;
      error = fallbackRes.error;
    }
    if (error || !data) continue;
    data.forEach((row: any) => {
      results.push({
        id: row.id,
        avatar: row.avatar || null,
        banner: row.banner ?? null,
        banner_color: row.banner_color ?? null,
        updated_at: row.updated_at || null,
      });
    });
  }
  return results;
}

export async function fetchCloudProfilesByIds(userIds: string[]): Promise<CloudPublicProfile[]> {
  const client = getSupabaseClient();
  const ids = Array.from(new Set(userIds.filter(id => id && !id.startsWith('usr_custom_') && id !== 'usr_me')));
  if (!client || ids.length === 0) return [];

  const primaryRes = await client
    .from('spytify_profiles')
    .select('id, username, display_name, avatar, banner, banner_color, bio, thought')
    .in('id', ids);
  let data: any[] | null = primaryRes.data;
  let error: any = primaryRes.error;
  if (error && isMissingBannerColumnError(error)) {
    const fallbackRes = await client
      .from('spytify_profiles')
      .select('id, username, display_name, avatar, bio, thought')
      .in('id', ids);
    data = fallbackRes.data;
    error = fallbackRes.error;
  }
  if (error) throw new Error(`Không thể tải hồ sơ thành viên: ${error.message}`);
  return (data || []).map((row: any) => ({
    id: row.id,
    username: row.username || 'operative',
    display_name: row.display_name || row.username || 'Operative',
    avatar: row.avatar || null,
    banner: row.banner ?? null,
    banner_color: row.banner_color ?? null,
    bio: row.bio ?? null,
    thought: row.thought ?? null,
  }));
}

export async function fetchCloudProfileUpdatesSince(since: string): Promise<CloudProfileUpdate[]> {
  const client = getSupabaseClient();
  if (!client) return [];
  const primaryRes = await client
    .from('spytify_profiles')
    .select('id, username, display_name, avatar, banner, banner_color, bio, thought, updated_at')
    .gt('updated_at', since)
    .order('updated_at', { ascending: true })
    .limit(1000);
  let data: any[] | null = primaryRes.data;
  let error: any = primaryRes.error;
  if (error && isMissingBannerColumnError(error)) {
    const fallbackRes = await client
      .from('spytify_profiles')
      .select('id, username, display_name, avatar, bio, thought, updated_at')
      .gt('updated_at', since)
      .order('updated_at', { ascending: true })
      .limit(1000);
    data = fallbackRes.data;
    error = fallbackRes.error;
  }
  if (error) throw new Error(`Không thể đồng bộ cập nhật hồ sơ: ${error.message}`);
  return (data || []).map((row: any) => ({
    id: row.id,
    username: row.username || 'operative',
    display_name: row.display_name || row.username || 'Operative',
    avatar: row.avatar || null,
    banner: row.banner ?? null,
    banner_color: row.banner_color ?? null,
    bio: row.bio ?? null,
    thought: row.thought ?? null,
    updated_at: row.updated_at,
  }));
}

export interface CloudFollowEdge {
  followerId: string;
  targetId: string;
  followerUsername: string;
  followerDisplayName: string;
  followerAvatar: string | null;
  createdAt: string;
}

const FOLLOW_GRAPH_ROOM_ID = 'spytify_follow_graph';

/**
 * Fetches all follow / friend request edges involving `userId` (either as follower or target)
 */
export async function fetchCloudFollowGraph(userId: string): Promise<{
  myFollowingIds: string[];
  followersOfMe: CloudFollowEdge[];
}> {
  if (!userId) return { myFollowingIds: [], followersOfMe: [] };
  const apiRes = await callCommunityApi('fetch_follow_graph', {});
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return {
      myFollowingIds: Array.isArray(apiRes.data.myFollowingIds) ? apiRes.data.myFollowingIds : [],
      followersOfMe: Array.isArray(apiRes.data.followersOfMe) ? apiRes.data.followersOfMe : [],
    };
  }
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503) {
    return { myFollowingIds: [], followersOfMe: [] };
  }
  const client = getSupabaseClient();
  if (!client) return { myFollowingIds: [], followersOfMe: [] };
  try {
    const { data, error } = await client
      .from('spytify_direct_messages')
      .select('sender_id, receiver_id, sender_username, sender_display_name, created_at')
      .eq('room_id', FOLLOW_GRAPH_ROOM_ID)
      .or(`sender_id.eq.${userId},receiver_id.eq.${userId}`);

    if (error || !data) return { myFollowingIds: [], followersOfMe: [] };

    const myFollowingIds: string[] = [];
    const followersOfMe: CloudFollowEdge[] = [];

    for (const row of data as any[]) {
      if (row.sender_id === userId && row.receiver_id) {
        myFollowingIds.push(row.receiver_id);
      } else if (row.receiver_id === userId && row.sender_id) {
        followersOfMe.push({
          followerId: row.sender_id,
          targetId: row.receiver_id,
          followerUsername: row.sender_username || 'operative',
          followerDisplayName: row.sender_display_name || row.sender_username || 'Operative',
          followerAvatar: null,
          createdAt: row.created_at || '',
        });
      }
    }

    return { myFollowingIds, followersOfMe };
  } catch {
    return { myFollowingIds: [], followersOfMe: [] };
  }
}

/**
 * Records a follow / friend request from `follower` to `targetId` in Supabase Cloud
 */
export async function pushCloudFollow(
  follower: { id: string; username: string; display_name: string; avatar?: string | null },
  targetId: string
): Promise<void> {
  if (!follower?.id || !targetId || follower.id === targetId) return;
  const apiRes = await callCommunityApi('push_follow', { targetId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return;
  }
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503) {
    return;
  }
  const client = getSupabaseClient();
  if (!client) return;
  try {
    await client.from('spytify_direct_messages').upsert(
      {
        id: `follow_${follower.id}_${targetId}`,
        room_id: FOLLOW_GRAPH_ROOM_ID,
        sender_id: follower.id,
        receiver_id: targetId,
        sender_username: follower.username,
        sender_display_name: follower.display_name,
        sender_avatar: follower.avatar || null,
        content: 'FOLLOW',
        created_at: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
        sent_at: new Date().toISOString(),
      },
      { onConflict: 'id' }
    );
  } catch {}
}

/**
 * Removes a follow / friend request edge from `followerId` to `targetId` in Supabase Cloud
 */
export async function removeCloudFollow(followerId: string, targetId: string): Promise<void> {
  if (!followerId || !targetId) return;
  const apiRes = await callCommunityApi('remove_follow', { targetId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return;
  }
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503) {
    return;
  }
  const client = getSupabaseClient();
  if (!client) return;
  try {
    await client
      .from('spytify_direct_messages')
      .delete()
      .eq('id', `follow_${followerId}_${targetId}`);
  } catch {}
}

// ============================================================================
// CLOUD SERVER REGISTRY & SERVER INVITE SYSTEM
// ============================================================================

const SERVERS_REGISTRY_ROOM_ID = 'spytify_servers_registry';
const SERVER_INVITES_ROOM_ID = 'spytify_server_invites';
const GLOBAL_DELETED_SERVERS_KEY = 'spytify_deleted_server_ids_global';

export function getDeletedServerIds(userId?: string | null): Set<string> {
  const ids = new Set<string>();
  try {
    const globalRaw = localStorage.getItem(GLOBAL_DELETED_SERVERS_KEY);
    if (globalRaw) {
      const parsed = JSON.parse(globalRaw);
      if (Array.isArray(parsed)) parsed.forEach(id => typeof id === 'string' && ids.add(id));
    }
    if (userId) {
      const userRaw = localStorage.getItem(`spytify_deleted_server_ids_${userId}`);
      if (userRaw) {
        const parsed = JSON.parse(userRaw);
        if (Array.isArray(parsed)) parsed.forEach(id => typeof id === 'string' && ids.add(id));
      }
    }
  } catch {}
  return ids;
}

export function recordDeletedServerId(serverId: string, userId?: string | null): void {
  if (!serverId || serverId === 'srv_none') return;
  try {
    const current = getDeletedServerIds(userId);
    current.add(serverId);
    const arr = Array.from(current);
    localStorage.setItem(GLOBAL_DELETED_SERVERS_KEY, JSON.stringify(arr));
    if (userId) {
      localStorage.setItem(`spytify_deleted_server_ids_${userId}`, JSON.stringify(arr));
    }
  } catch {}
}

export function clearDeletedServerId(serverId: string, userId?: string | null): void {
  if (!serverId || serverId === 'srv_none') return;
  try {
    const stripIdFromKey = (storageKey: string) => {
      const raw = localStorage.getItem(storageKey);
      if (!raw) return;
      const parsed = JSON.parse(raw);
      if (!Array.isArray(parsed)) return;
      const next = parsed.filter(id => id !== serverId);
      localStorage.setItem(storageKey, JSON.stringify(next));
    };
    stripIdFromKey(GLOBAL_DELETED_SERVERS_KEY);
    if (userId) {
      stripIdFromKey(`spytify_deleted_server_ids_${userId}`);
    } else {
      for (let i = 0; i < localStorage.length; i++) {
        const key = localStorage.key(i);
        if (key && key.startsWith('spytify_deleted_server_ids_')) {
          stripIdFromKey(key);
        }
      }
    }
  } catch {}
}

export function isServerDeleted(serverId: string, userId?: string | null): boolean {
  if (!serverId || serverId === 'srv_none') return false;
  return getDeletedServerIds(userId).has(serverId);
}

export interface CloudServerInvite {
  id: string;
  serverId: string;
  serverName: string;
  serverIcon: string;
  serverColor: string;
  inviterId: string;
  inviterUsername: string;
  inviterDisplayName: string;
  inviterAvatar?: string | null;
  targetUserId: string;
  createdAt: string;
}

/**
 * Syncs a custom CommunityServer definition to Supabase Cloud so invite links
 * (`spytify://station/join/...`) and invited members can load and join the server across accounts.
 */
export async function pushCloudServer(server: any): Promise<boolean> {
  const client = getSupabaseClient();
  if (!client || !server?.id || server.id === 'srv_none') return false;
  if (isServerDeleted(server.id, server.owner_id)) {
    console.warn(`[pushCloudServer] Blocked resurrecting deleted server: ${server.id}`);
    return false;
  }
  try {
    const cleanMemberIds = Array.isArray(server.member_ids)
      ? Array.from(new Set(server.member_ids.filter((id: string) => id && id !== 'usr_me')))
      : [];
    if (server.owner_id && server.owner_id !== 'usr_me' && !cleanMemberIds.includes(server.owner_id)) {
      cleanMemberIds.push(server.owner_id);
    }
    const cleanModeratorIds = Array.isArray(server.moderator_ids)
      ? Array.from(new Set(server.moderator_ids.filter((id: string) => id && id !== 'usr_me')))
      : [];
    let resolvedIcon = server.icon;
    if (typeof resolvedIcon === 'string' && resolvedIcon.startsWith('data:image/')) {
      const r2IconUrl = await uploadImageToR2('servers', server.id, resolvedIcon);
      if (r2IconUrl) resolvedIcon = r2IconUrl;
    }
    const cleanServer = {
      ...server,
      icon: resolvedIcon,
      member_ids: cleanMemberIds,
      moderator_ids: cleanModeratorIds,
    };

    const apiRes = await callCommunityApi('save_server', { server: cleanServer });
    if (apiRes.status === 200 && apiRes.data?.ok) {
      return true;
    }
    if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503 && apiRes.status !== 401) {
      console.warn('[pushCloudServer] Server mutation rejected:', apiRes.data?.error);
      return false;
    }

    const sentAt = new Date().toISOString();
    const { error: communityError } = await client.from('spytify_community_servers').upsert(
      {
        id: cleanServer.id,
        owner_id: cleanServer.owner_id || 'usr_me',
        server_data: cleanServer,
        deleted: false,
        updated_at: sentAt,
      },
      { onConflict: 'id' }
    );
    if (communityError) {
      console.warn('Dedicated community server save failed:', communityError);
    }

    const { error: legacyError } = await client.from('spytify_direct_messages').upsert(
      {
        id: `srv_reg_${cleanServer.id}`,
        room_id: SERVERS_REGISTRY_ROOM_ID,
        sender_id: cleanServer.owner_id || 'usr_me',
        receiver_id: cleanServer.id,
        sender_username: cleanServer.name || 'Server',
        sender_display_name: cleanServer.name || 'Server',
        sender_avatar: cleanServer.icon || '🎧',
        content: JSON.stringify(cleanServer),
        created_at: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
        sent_at: sentAt,
      },
      { onConflict: 'id' }
    );
    if (legacyError) {
      console.warn('Legacy cloud server save failed:', legacyError);
    }
    return !communityError || !legacyError;
  } catch (error) {
    console.warn('Supabase cloud server sync failed:', error);
    return false;
  }
}

export async function deleteCloudServer(serverId: string, userId?: string | null): Promise<void> {
  if (!serverId) return;
  recordDeletedServerId(serverId, userId);
  const apiRes = await callCommunityApi('delete_server', { serverId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return;
  }
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503 && apiRes.status !== 401) {
    console.warn('[deleteCloudServer] Rejected:', apiRes.data?.error);
    return;
  }
  const client = getSupabaseClient();
  if (!client) return;
  const updatedAt = new Date().toISOString();

  // 1. Xóa toàn bộ tin nhắn chat thuộc máy chủ này trong Supabase Cloud để giải phóng dung lượng
  try {
    await client
      .from('spytify_community_messages')
      .delete()
      .eq('server_id', serverId);
  } catch (err) {
    console.warn('Could not purge cloud messages for deleted server:', err);
  }
  try {
    await client
      .from('spytify_direct_messages')
      .delete()
      .like('room_id', `spytify_srv_chat_${serverId}%`);
  } catch (err) {
    console.warn('Could not purge legacy direct messages for deleted server:', err);
  }
  try {
    await client
      .from('spytify_direct_messages')
      .delete()
      .like('id', `srv_inv_${serverId}%`);
  } catch (err) {
    console.warn('Could not purge legacy server invites for deleted server:', err);
  }

  // 2. Đánh dấu xóa server để thông báo Realtime cho các client khác
  try {
    await client.from('spytify_community_servers').upsert(
      {
        id: serverId,
        owner_id: '',
        server_data: { id: serverId, deleted: true },
        deleted: true,
        updated_at: updatedAt,
      },
      { onConflict: 'id' }
    );
  } catch {}

  // 3. Đánh dấu bản ghi legacy registry là deleted vĩnh viễn để mọi client tự động gỡ bỏ
  const { error: legacyError } = await client
    .from('spytify_direct_messages')
    .upsert(
      {
        id: `srv_reg_${serverId}`,
        room_id: SERVERS_REGISTRY_ROOM_ID,
        sender_id: 'system',
        receiver_id: serverId,
        sender_username: 'System',
        sender_display_name: 'System',
        content: JSON.stringify({ id: serverId, deleted: true }),
        sent_at: updatedAt,
      },
      { onConflict: 'id' }
    );
  if (legacyError) console.warn('Legacy cloud server deletion failed:', legacyError);
}

export async function fetchCloudServerById(serverId: string): Promise<any | null> {
  if (!serverId) return null;
  const cleanId = serverId.trim().replace(/^spytify:\/\/station\/join\//i, '').trim();
  const apiRes = await callCommunityApi('fetch_server_by_id', { serverId: cleanId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (!apiRes.data.server) return null;
    clearDeletedServerId(cleanId);
    return sanitizeCloudServer(apiRes.data.server);
  }

  const client = getSupabaseClient();
  if (!client) return null;
  try {

    const { data: communityRow, error: communityError } = await client
      .from('spytify_community_servers')
      .select('server_data, deleted')
      .eq('id', cleanId)
      .maybeSingle();
    if (communityError) {
      console.warn('Dedicated community server fetch failed; trying legacy registry:', communityError);
    } else if (communityRow) {
      if (communityRow.deleted) {
        recordDeletedServerId(cleanId);
        return null;
      }
      const server =
        typeof communityRow.server_data === 'string'
          ? JSON.parse(communityRow.server_data)
          : communityRow.server_data;
      if (server?.id) clearDeletedServerId(cleanId);
      return server?.id ? sanitizeCloudServer(server) : null;
    }

    const { data, error } = await client
      .from('spytify_direct_messages')
      .select('content')
      .eq('id', `srv_reg_${cleanId}`)
      .maybeSingle();
    if (error || !data?.content) return null;
    const server = JSON.parse(data.content);
    if (server?.deleted) {
      recordDeletedServerId(cleanId);
      return null;
    }
    clearDeletedServerId(cleanId);
    return sanitizeCloudServer(server);
  } catch {
    return null;
  }
}

export interface CloudServerMembershipAudit {
  activeServers: any[];
  removedServerIds: string[];
  syncCursor?: string;
  ok?: boolean;
}

export async function fetchCloudServerMembershipAudit(
  userId: string,
  since?: string
): Promise<CloudServerMembershipAudit> {
  if (!userId) return { activeServers: [], removedServerIds: [], ok: false };
  try {
    let communityResult: { data: any[] | null; error: any } = { data: null, error: null };
    let legacyResult: { data: any[] | null; error: any } = { data: null, error: null };

    const apiRes = await callCommunityApi('fetch_servers_audit', { since });
    if (apiRes.status === 200 && apiRes.data?.ok) {
      communityResult = { data: apiRes.data.communityRows || [], error: null };
      legacyResult = { data: apiRes.data.legacyRows || [], error: null };
    } else {
      const client = getSupabaseClient();
      if (!client) return { activeServers: [], removedServerIds: [], ok: false };
      let communityQuery = client
        .from('spytify_community_servers')
        .select('id, server_data, deleted, updated_at');
      if (since) {
        communityQuery = communityQuery.gt('updated_at', since);
      }

      communityResult = await communityQuery.order('updated_at', { ascending: true });
      if (communityResult.error) {
        console.warn('Dedicated community server registry fetch failed:', communityResult.error);
      }

      const shouldQueryLegacy =
        Boolean(communityResult.error) || (!since && (!communityResult.data || communityResult.data.length === 0));
      if (shouldQueryLegacy) {
        let legacyQuery = client
          .from('spytify_direct_messages')
          .select('content, sent_at')
          .eq('room_id', SERVERS_REGISTRY_ROOM_ID);
        if (since) {
          legacyQuery = legacyQuery.gt('sent_at', since);
        }
        legacyResult = await legacyQuery.order('sent_at', { ascending: true });
        if (legacyResult.error) {
          console.warn('Legacy community server registry fetch failed:', legacyResult.error);
        }
      }

      const queryOk = !communityResult.error || (shouldQueryLegacy && !legacyResult.error);
      if (!queryOk) {
        return { activeServers: [], removedServerIds: [], ok: false };
      }
      if (
        apiRes.status === 401 &&
        (communityResult.data || []).length === 0 &&
        (legacyResult.data || []).length === 0
      ) {
        return { activeServers: [], removedServerIds: [], ok: false };
      }
    }

    const serversById = new Map<string, { server: any; timestamp: string; deleted: boolean }>();
    const addServerRecord = (server: any, timestamp?: string, deleted = false) => {
      const sanitized = server ? sanitizeCloudServer(server) : null;
      if (!sanitized?.id || sanitized.id === 'srv_none') return;
      const updatedAt = timestamp || '';
      const existing = serversById.get(sanitized.id);
      if (!existing || updatedAt >= existing.timestamp) {
        serversById.set(sanitized.id, { server: sanitized, timestamp: updatedAt, deleted: deleted || Boolean(sanitized.deleted) });
      }
    };

    (legacyResult.data || []).forEach(row => {
      if (!row?.content) return;
      try {
        const parsed = JSON.parse(row.content);
        const isDeleted = Boolean(parsed?.deleted);
        addServerRecord(parsed, row.sent_at || undefined, isDeleted);
      } catch (error) {
        console.warn('Could not parse a legacy community server record:', error);
      }
    });
    (communityResult.data || []).forEach(row => {
      const server =
        typeof row.server_data === 'string' ? JSON.parse(row.server_data) : row.server_data;
      addServerRecord(server, row.updated_at || undefined, Boolean(row.deleted));
    });

    const activeServers: any[] = [];
    const removedServerIds: string[] = [];
    let syncCursor: string | undefined;
    for (const [serverId, record] of serversById) {
      const { server, timestamp, deleted } = record;
      if (timestamp && (!syncCursor || timestamp > syncCursor)) syncCursor = timestamp;
      if (deleted || server.deleted) {
        recordDeletedServerId(serverId, userId);
        removedServerIds.push(serverId);
        continue;
      }
      if (isServerDeleted(serverId, userId)) {
        clearDeletedServerId(serverId, userId);
      }
      // Tuyệt đối không dùng 'usr_me' làm điều kiện thành viên vì mọi server cũ đều có 'usr_me'
      const isOwner = server.owner_id === userId;
      const isKicked = Array.isArray(server.kicked_ids) && server.kicked_ids.includes(userId);
      const isMember = Array.isArray(server.member_ids) && server.member_ids.includes(userId);
      const isMod = Array.isArray(server.moderator_ids) && server.moderator_ids.includes(userId);
      if (!isOwner && isKicked) {
        removedServerIds.push(server.id);
      } else if (isOwner || isMember || isMod) {
        const cleanMemberIds = Array.isArray(server.member_ids)
          ? Array.from(new Set(server.member_ids.filter((id: string) => id && id !== 'usr_me')))
          : [];
        if (server.owner_id && server.owner_id !== 'usr_me' && !cleanMemberIds.includes(server.owner_id)) {
          cleanMemberIds.push(server.owner_id);
        }
        activeServers.push({
          ...server,
          member_ids: cleanMemberIds,
        });
      } else {
        removedServerIds.push(server.id);
      }
    }
    return { activeServers, removedServerIds, syncCursor, ok: true };
  } catch (error) {
    console.warn('Supabase server registry sync failed:', error);
    return { activeServers: [], removedServerIds: [], ok: false };
  }
}

export async function fetchCloudServersForUser(userId: string): Promise<any[]> {
  const { activeServers } = await fetchCloudServerMembershipAudit(userId);
  return activeServers;
}

export async function pushCloudServerInvite(invite: CloudServerInvite): Promise<void> {
  if (!invite?.serverId || !invite?.targetUserId) return;
  const apiRes = await callCommunityApi('send_invite', { invite });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return;
  }
  const client = getSupabaseClient();
  if (!client) return;
  try {
    const rowId = `srv_inv_${invite.serverId}_${invite.targetUserId}`;
    const updatedAt = new Date().toISOString();
    const { error: communityError } = await client.from('spytify_community_invites').upsert(
      {
        id: rowId,
        server_id: invite.serverId,
        sender_id: invite.inviterId,
        receiver_id: invite.targetUserId,
        invite_data: { ...invite, id: rowId },
        created_at: invite.createdAt,
        updated_at: updatedAt,
      },
      { onConflict: 'id' }
    );
    if (communityError) {
      console.warn('Dedicated community invite save failed:', communityError);
    }

    const { error: legacyError } = await client.from('spytify_direct_messages').upsert(
      {
        id: rowId,
        room_id: SERVER_INVITES_ROOM_ID,
        sender_id: invite.inviterId,
        receiver_id: invite.targetUserId,
        sender_username: invite.inviterUsername,
        sender_display_name: invite.inviterDisplayName,
        sender_avatar: invite.inviterAvatar || null,
        content: JSON.stringify({ ...invite, id: rowId }),
        created_at: invite.createdAt,
        sent_at: updatedAt,
      },
      { onConflict: 'id' }
    );
    if (legacyError) console.warn('Legacy community invite save failed:', legacyError);
    if (communityError && legacyError) throw new Error(communityError.message);
  } catch (error) {
    console.warn('Supabase community invite sync failed:', error);
    throw error;
  }
}

export async function removeCloudServerInvite(serverId: string, targetUserId: string): Promise<void> {
  if (!serverId || !targetUserId) return;
  const apiRes = await callCommunityApi('remove_invite', { serverId, targetUserId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return;
  }
  const client = getSupabaseClient();
  if (!client) return;
  const rowId = `srv_inv_${serverId}_${targetUserId}`;
  const [communityResult, legacyResult] = await Promise.all([
    client.from('spytify_community_invites').delete().eq('id', rowId),
    client.from('spytify_direct_messages').delete().eq('id', rowId),
  ]);
  if (communityResult.error) {
    console.warn('Dedicated community invite removal failed:', communityResult.error);
  }
  if (legacyResult.error) {
    console.warn('Legacy community invite removal failed:', legacyResult.error);
  }
  if (communityResult.error && legacyResult.error) {
    throw new Error(communityResult.error.message);
  }
}

export async function fetchCloudServerInvites(
  userId: string
): Promise<{ incoming: CloudServerInvite[]; outgoing: CloudServerInvite[] }> {
  if (!userId) return { incoming: [], outgoing: [] };
  try {
    let communityResult: { data: any[] | null; error: any } = { data: null, error: null };
    let legacyResult: { data: any[] | null; error: any } = { data: null, error: null };
    const apiRes = await callCommunityApi('fetch_invites', {});
    if (apiRes.status === 200 && apiRes.data?.ok) {
      communityResult = { data: apiRes.data.communityRows || [], error: null };
      legacyResult = { data: apiRes.data.legacyRows || [], error: null };
    } else {
      const client = getSupabaseClient();
      if (!client) return { incoming: [], outgoing: [] };
      const [cRes, lRes] = await Promise.all([
        client
          .from('spytify_community_invites')
          .select('id, sender_id, receiver_id, invite_data')
          .or(`sender_id.eq.${userId},receiver_id.eq.${userId}`),
        client
          .from('spytify_direct_messages')
          .select('sender_id, receiver_id, content')
          .eq('room_id', SERVER_INVITES_ROOM_ID)
          .or(`sender_id.eq.${userId},receiver_id.eq.${userId}`),
      ]);
      communityResult = cRes;
      legacyResult = lRes;
    }
    if (communityResult.error) {
      console.warn('Dedicated community invite fetch failed:', communityResult.error);
    }
    if (legacyResult.error) {
      console.warn('Legacy community invite fetch failed:', legacyResult.error);
    }

    const invitesById = new Map<string, CloudServerInvite>();
    (legacyResult.data || []).forEach(row => {
      if (!row?.content) return;
      try {
        const invite = JSON.parse(row.content) as CloudServerInvite;
        if (invite?.id) invitesById.set(invite.id, invite);
      } catch (error) {
        console.warn('Could not parse a legacy community invite:', error);
      }
    });
    (communityResult.data || []).forEach(row => {
      const invite =
        typeof row.invite_data === 'string'
          ? JSON.parse(row.invite_data)
          : row.invite_data;
      if (invite?.id) invitesById.set(invite.id, invite as CloudServerInvite);
    });

    const incoming: CloudServerInvite[] = [];
    const outgoing: CloudServerInvite[] = [];
    invitesById.forEach(invite => {
      if (invite.targetUserId === userId) incoming.push(invite);
      else if (invite.inviterId === userId) outgoing.push(invite);
    });
    return { incoming, outgoing };
  } catch (error) {
    console.warn('Supabase community invite fetch failed:', error);
    return { incoming: [], outgoing: [] };
  }
}

/**
 * Xóa toàn bộ tin nhắn thuộc một kênh khi kênh đó bị xóa
 */
export async function deleteCloudChannelMessages(serverId: string, channelId: string): Promise<void> {
  const apiRes = await callCommunityApi('delete_channel_messages', { serverId, channelId });
  if (apiRes.status === 200 && apiRes.data?.ok) return;
  const client = getSupabaseClient();
  if (!client) return;
  try {
    await Promise.all([
      client
        .from('spytify_community_messages')
        .delete()
        .eq('server_id', serverId)
        .eq('channel_id', channelId),
      client
        .from('spytify_direct_messages')
        .delete()
        .eq('room_id', `spytify_srv_chat_${serverId}`)
        .eq('receiver_id', channelId),
    ]);
  } catch (err) {
    console.warn('Could not delete cloud channel messages:', err);
  }
}

/**
 * Tự động dọn dẹp các tin nhắn cũ hơn số giờ quy định trong Supabase Cloud (6h, 12h, 24h)
 */
export async function purgeCloudExpiredMessages(serverId: string, hours: number): Promise<void> {
  if (!serverId || hours <= 0) return;
  const thresholdIso = new Date(Date.now() - hours * 3600 * 1000).toISOString();
  const apiRes = await callCommunityApi('purge_expired_messages', { serverId, thresholdIso });
  if (apiRes.status === 200 && apiRes.data?.ok) return;
  const client = getSupabaseClient();
  if (!client) return;
  try {
    await Promise.all([
      client
        .from('spytify_community_messages')
        .delete()
        .eq('server_id', serverId)
        .lt('created_at', thresholdIso),
      client
        .from('spytify_direct_messages')
        .delete()
        .eq('room_id', `spytify_srv_chat_${serverId}`)
        .lt('sent_at', thresholdIso),
    ]);
  } catch (err) {
    console.warn('Could not purge cloud expired messages:', err);
  }
}

/**
 * Tự động xóa các tin nhắn riêng 1-1 cũ hơn số giờ quy định trong Supabase Cloud (6h, 12h, 24h)
 */
export async function purgeCloudExpiredDirectMessages(roomId: string, hours: number): Promise<void> {
  if (!roomId || (!hours && hours !== -1)) return;
  const durationMs = hours === -1 ? 30 * 1000 : hours * 3600 * 1000;
  const thresholdIso = new Date(Date.now() - durationMs).toISOString();
  const apiRes = await callCommunityApi('purge_expired_messages', { roomId, thresholdIso });
  if (apiRes.status === 200 && apiRes.data?.ok) return;
  const client = getSupabaseClient();
  if (!client) return;
  try {
    await client
      .from('spytify_direct_messages')
      .delete()
      .eq('room_id', roomId)
      .lt('sent_at', thresholdIso);
  } catch (err) {
    console.warn('Could not purge cloud expired direct messages:', err);
  }
}

/**
 * Cập nhật cấu hình tự động hủy tin nhắn riêng (0, 6h, 12h, 24h) lên Supabase Cloud
 */
export async function pushCloudDmAutoDelete(roomId: string, hours: number): Promise<void> {
  if (!roomId) return;
  const apiRes = await callCommunityApi('set_dm_auto_delete', { roomId, hours });
  if (apiRes.status === 200 && apiRes.data?.ok) return;
  const client = getSupabaseClient();
  if (!client) return;
  try {
    await client.from('spytify_direct_messages').upsert({
      id: `dm_autodel_${roomId}`,
      room_id: `settings_${roomId}`,
      sender_id: 'system',
      receiver_id: roomId,
      content: JSON.stringify({ roomId, autoDeleteHours: hours }),
      sent_at: new Date().toISOString(),
    }, { onConflict: 'id' });
  } catch (err) {
    console.warn('Could not push cloud DM auto-delete setting:', err);
  }
}

/**
 * Lấy cấu hình tự động hủy tin nhắn riêng từ Supabase Cloud
 */
export async function fetchCloudDmAutoDelete(roomId: string): Promise<number> {
  if (!roomId) return 0;
  const apiRes = await callCommunityApi('get_dm_auto_delete', { roomId });
  if (apiRes.status === 200 && apiRes.data?.ok) {
    return Number(apiRes.data.hours) || 0;
  }
  const client = getSupabaseClient();
  if (!client) return 0;
  try {
    const { data, error } = await client
      .from('spytify_direct_messages')
      .select('content')
      .eq('id', `dm_autodel_${roomId}`)
      .maybeSingle();
    if (error || !data?.content) return 0;
    const parsed = JSON.parse(data.content);
    return Number(parsed.autoDeleteHours) || 0;
  } catch {
    return 0;
  }
}

/**
 * Xóa một tin nhắn riêng cụ thể trên Supabase Cloud
 */
export async function deleteCloudDirectMessage(messageId: string): Promise<boolean> {
  if (!messageId) return false;
  const apiRes = await callCommunityApi('delete_message', { messageId });
  if (apiRes.status === 200 && apiRes.data?.ok) return true;
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503) return false;
  const client = getSupabaseClient();
  if (!client) return false;
  try {
    const { error } = await client.from('spytify_direct_messages').delete().eq('id', messageId);
    return !error;
  } catch (err) {
    console.warn('Could not delete cloud direct message:', err);
    return false;
  }
}

export async function deleteCloudServerMessage(messageId: string): Promise<boolean> {
  if (!messageId) return false;
  const apiRes = await callCommunityApi('delete_message', { messageId });
  if (apiRes.status === 200 && apiRes.data?.ok) return true;
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503) return false;
  const client = getSupabaseClient();
  if (!client) return false;
  try {
    const results = await Promise.all([
      client.from('spytify_community_messages').delete().eq('id', messageId),
      client.from('spytify_direct_messages').delete().eq('id', messageId),
    ]);
    return results.some(r => !r.error);
  } catch (err) {
    console.warn('Could not delete cloud server message:', err);
    return false;
  }
}

/**
 * Chỉnh sửa nội dung một tin nhắn riêng cụ thể trên Supabase Cloud (qua /api/community)
 */
export async function editCloudDirectMessage(messageId: string, content: string): Promise<boolean> {
  if (!messageId) return false;
  const apiRes = await callCommunityApi('edit_message', { messageId, content });
  return apiRes.status === 200 && Boolean(apiRes.data?.ok);
}

export async function editCloudServerMessage(messageId: string, content: string): Promise<boolean> {
  if (!messageId) return false;
  const apiRes = await callCommunityApi('edit_message', { messageId, content });
  return apiRes.status === 200 && Boolean(apiRes.data?.ok);
}

export async function pinCloudMessage(
  messageId: string,
  pinned: boolean,
  _fallbackEncodedContent?: string
): Promise<boolean> {
  if (!messageId) return false;
  const apiRes = await callCommunityApi('pin_message', { messageId, pinned });
  return apiRes.status === 200 && Boolean(apiRes.data?.ok);
}

/**
 * Xóa toàn bộ tin nhắn trong một phòng chat riêng 1-1 trên Supabase Cloud
 */
export async function clearCloudDirectMessages(roomId: string): Promise<boolean> {
  if (!roomId) return false;
  const apiRes = await callCommunityApi('clear_dm', { roomId });
  if (apiRes.status === 200 && apiRes.data?.ok) return true;
  if (apiRes.status > 0 && apiRes.status !== 404 && apiRes.status !== 503) return false;
  const client = getSupabaseClient();
  if (!client) return false;
  try {
    const { error } = await client.from('spytify_direct_messages').delete().eq('room_id', roomId);
    return !error;
  } catch (err) {
    console.warn('Could not clear cloud direct messages:', err);
    return false;
  }
}

export type SupportTicketCategory = 'bug' | 'security' | 'account' | 'feature' | 'other';

export interface SupportTicketAttachment {
  name: string;
  mimeType: string;
  dataUrl: string;
}

export interface SubmitSupportTicketResult {
  ok: boolean;
  ticketId?: string;
  saved?: boolean;
  emailSent?: boolean;
  supportEmail?: string;
  error?: string;
  status: number;
}

export async function submitSupportTicket(payload: {
  email: string;
  category: SupportTicketCategory;
  title: string;
  description: string;
  attachments?: SupportTicketAttachment[];
  appVersion?: string;
  platform?: string;
  username?: string;
}): Promise<SubmitSupportTicketResult> {
  const endpoint = resolveApiEndpoint(
    import.meta.env?.VITE_SUPPORT_TICKET_API_URL,
    '/api/support-ticket',
    `${DEFAULT_API_ORIGIN}/api/support-ticket`
  );
  const token = await getApiAuthToken().catch(() => null);
  const hasAttachments = Array.isArray(payload.attachments) && payload.attachments.length > 0;
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  const timeoutId = controller ? setTimeout(() => controller.abort(), hasAttachments ? 20_000 : 10_000) : null;

  try {
    const attestHeaders = await getClientAttestationHeaders('POST', '/api/support-ticket');
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      ...attestHeaders,
    };
    if (token) {
      headers.Authorization = `Bearer ${token}`;
    }
    const res = await fetch(endpoint, {
      method: 'POST',
      headers,
      body: JSON.stringify(payload),
      signal: controller?.signal,
    });
    const data = await res.json().catch(() => null);
    if (res.ok && data?.ok) {
      return {
        ok: true,
        ticketId: data.ticketId,
        saved: Boolean(data.saved),
        emailSent: Boolean(data.emailSent),
        supportEmail: data.supportEmail,
        status: res.status,
      };
    }
    return {
      ok: false,
      error: data?.error || `HTTP ${res.status}`,
      supportEmail: data?.supportEmail,
      status: res.status,
    };
  } catch (err: any) {
    return {
      ok: false,
      error: err?.message || 'Network error',
      status: 503,
    };
  } finally {
    if (timeoutId !== null) clearTimeout(timeoutId);
  }
}

export async function cloudLogoutAllDevices(): Promise<{
  ok: boolean;
  tokenVersion?: number;
  error?: string;
}> {
  const apiRes = await callAccountApi('logout_all_devices', {});
  if (apiRes.status === 200 && apiRes.data?.ok) {
    if (typeof apiRes.data?.token === 'string' && apiRes.data.token.trim()) {
      saveSpytifyApiToken(apiRes.data.token);
    }
    return {
      ok: true,
      tokenVersion: Number(apiRes.data?.tokenVersion) || undefined,
    };
  }
  return {
    ok: false,
    error: apiRes.data?.error || `HTTP ${apiRes.status}`,
  };
}






