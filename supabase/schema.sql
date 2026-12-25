-- Spytify schema for a complete Supabase instance, including self-hosted Supabase.
-- This does not work on standalone PostgreSQL: the Supabase Storage schema and
-- anon/authenticated roles must already exist.
-- Run as a database admin after initializing the Supabase stack.
-- Configure Spytify with the instance URL and anon/publishable key. Never put the
-- service_role key in the desktop app.
--
-- Access model: anon/authenticated may only read safe public profile columns and
-- the public OTA config row. Every library/community/DM mutation goes through the
-- Vercel API using service_role. Credentials, emails, Google IDs and 2FA secrets
-- are never readable by the public key.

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
    thought TEXT,
    accent_color TEXT DEFAULT '#FF2A55',
    theme_mode TEXT DEFAULT 'dark',
    language TEXT DEFAULT 'vi',
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now())
);

ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS password_hash TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS salt TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS google_id TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS bio TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS thought TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS banner TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS banner_color TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_enabled BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_secret TEXT;
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_scope TEXT NOT NULL DEFAULT 'both';
ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS token_version INTEGER NOT NULL DEFAULT 1;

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
CREATE INDEX IF NOT EXISTS idx_spytify_dm_room_sent
    ON public.spytify_direct_messages(room_id, sent_at DESC);
CREATE INDEX IF NOT EXISTS idx_spytify_dm_receiver_sent
    ON public.spytify_direct_messages(receiver_id, sent_at DESC);

CREATE TABLE IF NOT EXISTS public.spytify_community_servers (
    id TEXT PRIMARY KEY,
    owner_id TEXT NOT NULL,
    server_data JSONB NOT NULL,
    deleted BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now())
);
ALTER TABLE public.spytify_community_servers
    ADD COLUMN IF NOT EXISTS deleted BOOLEAN NOT NULL DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS idx_spytify_community_servers_owner
    ON public.spytify_community_servers(owner_id);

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
CREATE INDEX IF NOT EXISTS idx_spytify_community_messages_room_sent
    ON public.spytify_community_messages(server_id, channel_id, sent_at DESC);

CREATE TABLE IF NOT EXISTS public.spytify_community_invites (
    id TEXT PRIMARY KEY,
    server_id TEXT NOT NULL,
    sender_id TEXT NOT NULL,
    receiver_id TEXT NOT NULL,
    invite_data JSONB NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT timezone('utc'::text, now())
);
CREATE INDEX IF NOT EXISTS idx_spytify_community_invites_receiver
    ON public.spytify_community_invites(receiver_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_spytify_community_invites_sender
    ON public.spytify_community_invites(sender_id, updated_at DESC);

GRANT USAGE ON SCHEMA public TO anon, authenticated;

-- Profiles: public display columns only; secrets stay service_role-only.
REVOKE ALL ON public.spytify_profiles FROM anon, authenticated;
GRANT SELECT (
    id,
    username,
    display_name,
    avatar,
    banner,
    banner_color,
    bio,
    thought,
    accent_color,
    theme_mode,
    language,
    updated_at
) ON public.spytify_profiles TO anon, authenticated;
GRANT ALL ON public.spytify_profiles TO service_role;

-- Library data is only read/written through /api/library (service_role).
REVOKE ALL ON public.spytify_albums FROM anon, authenticated;
REVOKE ALL ON public.spytify_favorites FROM anon, authenticated;
REVOKE ALL ON public.spytify_history FROM anon, authenticated;
GRANT ALL ON public.spytify_albums TO service_role;
GRANT ALL ON public.spytify_favorites TO service_role;
GRANT ALL ON public.spytify_history TO service_role;

-- Direct messages: public clients may only read the OTA config row.
REVOKE ALL ON public.spytify_direct_messages FROM anon, authenticated;
GRANT SELECT (id, content, sent_at) ON public.spytify_direct_messages TO anon, authenticated;
GRANT ALL ON public.spytify_direct_messages TO service_role;

-- Community data is only read/written through /api/community (service_role).
REVOKE ALL ON public.spytify_community_servers FROM anon, authenticated;
REVOKE ALL ON public.spytify_community_messages FROM anon, authenticated;
REVOKE ALL ON public.spytify_community_invites FROM anon, authenticated;
GRANT ALL ON public.spytify_community_servers TO service_role;
GRANT ALL ON public.spytify_community_messages TO service_role;
GRANT ALL ON public.spytify_community_invites TO service_role;

ALTER TABLE public.spytify_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_albums ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_favorites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_direct_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_community_servers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_community_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.spytify_community_invites ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read-write for spytify_profiles" ON public.spytify_profiles;
DROP POLICY IF EXISTS "Public read safe profiles" ON public.spytify_profiles;
CREATE POLICY "Public read safe profiles"
    ON public.spytify_profiles FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "Allow public read-write for spytify_direct_messages" ON public.spytify_direct_messages;
DROP POLICY IF EXISTS "Public read remote config only" ON public.spytify_direct_messages;
CREATE POLICY "Public read remote config only"
    ON public.spytify_direct_messages FOR SELECT TO anon, authenticated
    USING (id = 'remote_config_current');

DROP POLICY IF EXISTS "Allow public read-write for spytify_albums" ON public.spytify_albums;
DROP POLICY IF EXISTS "Allow public read-write for spytify_favorites" ON public.spytify_favorites;
DROP POLICY IF EXISTS "Allow public read-write for spytify_history" ON public.spytify_history;
DROP POLICY IF EXISTS "Allow public read-write for spytify_community_servers" ON public.spytify_community_servers;
DROP POLICY IF EXISTS "Allow public read-write for spytify_community_messages" ON public.spytify_community_messages;
DROP POLICY IF EXISTS "Allow public read-write for spytify_community_invites" ON public.spytify_community_invites;

INSERT INTO storage.buckets (id, name, public, file_size_limit)
VALUES ('spytify-chat-files', 'spytify-chat-files', false, 1048576)
ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 1048576;

REVOKE USAGE ON SCHEMA storage FROM anon;
GRANT USAGE ON SCHEMA storage TO authenticated;
REVOKE SELECT, INSERT ON storage.objects FROM anon;
GRANT SELECT, INSERT ON storage.objects TO authenticated;
DROP POLICY IF EXISTS "Spytify chat files read" ON storage.objects;
CREATE POLICY "Spytify chat files read" ON storage.objects
    FOR SELECT TO authenticated
    USING (bucket_id = 'spytify-chat-files');
DROP POLICY IF EXISTS "Spytify chat files upload" ON storage.objects;
CREATE POLICY "Spytify chat files upload" ON storage.objects
    FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'spytify-chat-files');

-- Private music catalog (see supabase_catalog.sql for the standalone migration).
CREATE TABLE IF NOT EXISTS public.catalog_artists (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    stage_name TEXT NOT NULL,
    bio TEXT NOT NULL DEFAULT '',
    avatar_url TEXT,
    status TEXT NOT NULL DEFAULT 'pending',
    review_note TEXT,
    reviewed_by TEXT,
    reviewed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_catalog_artists_user ON public.catalog_artists(user_id);
CREATE INDEX IF NOT EXISTS idx_catalog_artists_status ON public.catalog_artists(status);
CREATE TABLE IF NOT EXISTS public.catalog_albums (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    artist TEXT NOT NULL DEFAULT 'Unknown Artist',
    release_year INTEGER,
    cover_url TEXT,
    description TEXT,
    visibility TEXT NOT NULL DEFAULT 'private',
    status TEXT NOT NULL DEFAULT 'published',
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);
CREATE TABLE IF NOT EXISTS public.catalog_tracks (
    id TEXT PRIMARY KEY,
    album_id TEXT REFERENCES public.catalog_albums(id) ON DELETE CASCADE,
    track_no INTEGER NOT NULL DEFAULT 1,
    title TEXT NOT NULL,
    artist TEXT NOT NULL DEFAULT 'Unknown Artist',
    album TEXT NOT NULL DEFAULT '',
    duration_secs INTEGER NOT NULL DEFAULT 0,
    cover_url TEXT,
    storage_path TEXT,
    mime_type TEXT,
    size_bytes BIGINT,
    checksum_sha256 TEXT,
    status TEXT NOT NULL DEFAULT 'pending',
    created_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);
ALTER TABLE public.catalog_albums ADD COLUMN IF NOT EXISTS artist_id TEXT;
ALTER TABLE public.catalog_tracks ADD COLUMN IF NOT EXISTS artist_id TEXT;
ALTER TABLE public.catalog_tracks ADD COLUMN IF NOT EXISTS review_note TEXT;
ALTER TABLE public.catalog_tracks ADD COLUMN IF NOT EXISTS reviewed_by TEXT;
ALTER TABLE public.catalog_tracks ADD COLUMN IF NOT EXISTS reviewed_at TIMESTAMPTZ;
ALTER TABLE public.catalog_tracks ADD COLUMN IF NOT EXISTS video_storage_path TEXT;
ALTER TABLE public.catalog_tracks ADD COLUMN IF NOT EXISTS video_mime_type TEXT;
ALTER TABLE public.catalog_tracks ADD COLUMN IF NOT EXISTS video_size_bytes BIGINT;
CREATE INDEX IF NOT EXISTS idx_catalog_tracks_album ON public.catalog_tracks(album_id, track_no);
CREATE INDEX IF NOT EXISTS idx_catalog_tracks_status ON public.catalog_tracks(status);
CREATE INDEX IF NOT EXISTS idx_catalog_tracks_artist ON public.catalog_tracks(artist_id);
CREATE INDEX IF NOT EXISTS idx_catalog_albums_artist ON public.catalog_albums(artist);
CREATE INDEX IF NOT EXISTS idx_catalog_albums_artist_id ON public.catalog_albums(artist_id);
ALTER TABLE public.catalog_artists ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.catalog_albums ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.catalog_tracks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.catalog_artists FROM anon, authenticated;
REVOKE ALL ON public.catalog_albums FROM anon, authenticated;
REVOKE ALL ON public.catalog_tracks FROM anon, authenticated;
GRANT ALL ON public.catalog_artists TO service_role;
GRANT ALL ON public.catalog_albums TO service_role;
GRANT ALL ON public.catalog_tracks TO service_role;
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'spytify-catalog-audio', 'spytify-catalog-audio', false, 104857600,
    ARRAY['audio/mpeg','audio/mp3','audio/mp4','audio/x-m4a','audio/aac','audio/flac','audio/x-flac','audio/wav','audio/x-wav','audio/ogg','audio/opus','audio/webm','video/mp4','video/webm']
)
ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 104857600, allowed_mime_types = EXCLUDED.allowed_mime_types;
