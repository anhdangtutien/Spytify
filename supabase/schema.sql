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

-- Premium, mã quà tặng, lượt AI và nhật ký admin (cùng nội dung với supabase_premium_and_admin.sql).
-- 1) Cột gói và khóa tài khoản
ALTER TABLE public.spytify_profiles
    ADD COLUMN IF NOT EXISTS plan_tier TEXT NOT NULL DEFAULT 'free',
    ADD COLUMN IF NOT EXISTS premium_expires_at TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS premium_lifetime BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS premium_granted_at TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS premium_granted_by TEXT,
    ADD COLUMN IF NOT EXISTS premium_source TEXT NOT NULL DEFAULT 'manual',
    ADD COLUMN IF NOT EXISTS premium_note TEXT,
    ADD COLUMN IF NOT EXISTS ai_daily_limit_override INTEGER,
    ADD COLUMN IF NOT EXISTS suspended_until TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS suspended_reason TEXT;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'spytify_profiles_plan_tier_chk') THEN
        ALTER TABLE public.spytify_profiles ADD CONSTRAINT spytify_profiles_plan_tier_chk
            CHECK (plan_tier IN ('free', 'premium'));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'spytify_profiles_premium_source_chk') THEN
        ALTER TABLE public.spytify_profiles ADD CONSTRAINT spytify_profiles_premium_source_chk
            CHECK (premium_source IN ('manual', 'giftcode', 'payment', 'tester', 'promo'));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_spytify_profiles_plan_tier
    ON public.spytify_profiles(plan_tier, premium_expires_at);

-- 2) Mã quà tặng. daily_ai_limit để trống nghĩa là theo mức chung của gói Premium.
CREATE TABLE IF NOT EXISTS public.spytify_premium_codes (
    code TEXT PRIMARY KEY,
    duration_days INTEGER CHECK (duration_days > 0),
    is_lifetime BOOLEAN NOT NULL DEFAULT false,
    daily_ai_limit INTEGER CHECK (daily_ai_limit >= 0),
    max_uses INTEGER NOT NULL DEFAULT 1 CHECK (max_uses > 0),
    used_count INTEGER NOT NULL DEFAULT 0,
    expires_at TIMESTAMP WITH TIME ZONE,
    revoked BOOLEAN NOT NULL DEFAULT false,
    created_by TEXT NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    note TEXT,
    CHECK (is_lifetime OR duration_days IS NOT NULL)
);

-- Mỗi tài khoản chỉ đổi một mã một lần, kể cả mã nhiều lượt.
CREATE TABLE IF NOT EXISTS public.spytify_premium_redemptions (
    code TEXT NOT NULL REFERENCES public.spytify_premium_codes(code),
    user_id TEXT NOT NULL,
    redeemed_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
    PRIMARY KEY (code, user_id)
);

-- 3) Nhật ký admin
CREATE TABLE IF NOT EXISTS public.spytify_admin_audit_logs (
    id BIGSERIAL PRIMARY KEY,
    admin_id TEXT NOT NULL,
    admin_username TEXT,
    action TEXT NOT NULL,
    target_type TEXT,
    target_id TEXT,
    before_data JSONB,
    after_data JSONB,
    note TEXT,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_spytify_admin_audit_created
    ON public.spytify_admin_audit_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_spytify_admin_audit_target
    ON public.spytify_admin_audit_logs(target_type, target_id);

-- 4) Lượt trò chuyện AI mỗi ngày (ngày theo giờ Việt Nam) và cấu hình chung
CREATE TABLE IF NOT EXISTS public.spytify_ai_usage_daily (
    user_id TEXT NOT NULL,
    day DATE NOT NULL,
    used INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (day, user_id)
);

CREATE TABLE IF NOT EXISTS public.spytify_admin_settings (
    id TEXT PRIMARY KEY,
    value JSONB NOT NULL,
    updated_by TEXT,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'spytify_premium_codes', 'spytify_premium_redemptions', 'spytify_admin_audit_logs',
        'spytify_ai_usage_daily', 'spytify_admin_settings'
    ] LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', tbl);
        EXECUTE format('GRANT ALL ON public.%I TO service_role', tbl);
    END LOOP;
END $$;
REVOKE ALL ON SEQUENCE public.spytify_admin_audit_logs_id_seq FROM anon, authenticated;
GRANT USAGE, SELECT ON SEQUENCE public.spytify_admin_audit_logs_id_seq TO service_role;

-- 5) Trừ token AI. Trả về tổng token đã dùng, hoặc -1 khi đã hết hạn mức.
DROP FUNCTION IF EXISTS public.spytify_ai_consume(TEXT, DATE, INTEGER);
CREATE OR REPLACE FUNCTION public.spytify_ai_consume(
    p_user_id TEXT,
    p_day DATE,
    p_limit INTEGER,
    p_amount INTEGER DEFAULT 1
)
RETURNS INTEGER LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    v_used INTEGER;
    v_step INTEGER := GREATEST(COALESCE(p_amount, 1), 1);
BEGIN
    IF p_limit <= 0 THEN
        RETURN -1;
    END IF;
    INSERT INTO public.spytify_ai_usage_daily AS u (user_id, day, used)
    VALUES (p_user_id, p_day, v_step)
    ON CONFLICT (day, user_id) DO UPDATE
        SET used = u.used + v_step
        WHERE u.used < p_limit
    RETURNING u.used INTO v_used;
    RETURN COALESCE(v_used, -1);
END $$;

DROP FUNCTION IF EXISTS public.spytify_ai_refund(TEXT, DATE);
CREATE OR REPLACE FUNCTION public.spytify_ai_refund(
    p_user_id TEXT,
    p_day DATE,
    p_amount INTEGER DEFAULT 1
)
RETURNS VOID LANGUAGE sql SET search_path = '' AS $$
    UPDATE public.spytify_ai_usage_daily
    SET used = GREATEST(used - GREATEST(COALESCE(p_amount, 1), 1), 0)
    WHERE user_id = p_user_id AND day = p_day;
$$;

CREATE OR REPLACE FUNCTION public.spytify_ai_total(p_day DATE)
RETURNS BIGINT LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT COALESCE(SUM(used), 0) FROM public.spytify_ai_usage_daily WHERE day = p_day;
$$;

-- 6) Đổi mã quà tặng trong một giao dịch: hai người bấm cùng lúc không dùng chung lượt cuối.
CREATE OR REPLACE FUNCTION public.spytify_redeem_premium_code(p_code TEXT, p_user_id TEXT)
RETURNS JSONB LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    v_code public.spytify_premium_codes%ROWTYPE;
    v_user public.spytify_profiles%ROWTYPE;
    v_active BOOLEAN;
    v_expires TIMESTAMP WITH TIME ZONE;
BEGIN
    SELECT * INTO v_code FROM public.spytify_premium_codes WHERE code = p_code FOR UPDATE;
    IF NOT FOUND OR v_code.revoked THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_INVALID');
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.spytify_premium_redemptions r WHERE r.code = p_code AND r.user_id = p_user_id
    ) THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
    END IF;
    IF v_code.expires_at IS NOT NULL AND v_code.expires_at <= now() THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_EXPIRED');
    END IF;
    IF v_code.used_count >= v_code.max_uses THEN
        RETURN jsonb_build_object('ok', false, 'code', 'CODE_EXHAUSTED');
    END IF;

    SELECT * INTO v_user FROM public.spytify_profiles WHERE id = p_user_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'code', 'PROFILE_NOT_FOUND');
    END IF;
    IF v_user.plan_tier = 'premium' AND v_user.premium_lifetime THEN
        RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_LIFETIME');
    END IF;

    v_active := v_user.plan_tier = 'premium' AND COALESCE(v_user.premium_expires_at > now(), false);
    IF NOT v_code.is_lifetime THEN
        v_expires := (CASE WHEN v_active THEN v_user.premium_expires_at ELSE now() END)
            + make_interval(days => v_code.duration_days);
    END IF;

    UPDATE public.spytify_profiles SET
        plan_tier = 'premium',
        premium_lifetime = v_code.is_lifetime,
        premium_expires_at = v_expires,
        premium_granted_at = now(),
        premium_granted_by = v_code.created_by,
        premium_source = 'giftcode',
        premium_note = 'Giftcode ' || p_code,
        ai_daily_limit_override = COALESCE(
            v_code.daily_ai_limit, CASE WHEN v_active THEN v_user.ai_daily_limit_override END)
    WHERE id = p_user_id;
    INSERT INTO public.spytify_premium_redemptions (code, user_id) VALUES (p_code, p_user_id);
    UPDATE public.spytify_premium_codes SET used_count = used_count + 1 WHERE code = p_code;
    RETURN jsonb_build_object('ok', true);
END $$;

-- 7) Đăng xuất phiên Google. Phiên này do Supabase Auth giữ nên tăng token_version
-- không chạm tới. Trả về false khi không xóa được.
CREATE OR REPLACE FUNCTION public.spytify_revoke_google_sessions(p_auth_user_id TEXT)
RETURNS BOOLEAN LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    DELETE FROM auth.sessions WHERE user_id::text = p_auth_user_id;
    RETURN true;
EXCEPTION WHEN insufficient_privilege OR undefined_table OR invalid_schema_name THEN
    RETURN false;
END $$;

-- 8) Tạo máy chủ Spy Jam trong giới hạn của từng người.
-- Sổ đăng ký máy chủ lưu nội dung dạng chữ. Dòng hỏng trả về NULL thay vì làm lỗi cả câu lệnh.
CREATE OR REPLACE FUNCTION public.spytify_parse_json(p_text TEXT)
RETURNS JSONB LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
BEGIN
    RETURN p_text::JSONB;
EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
END $$;

-- Mỗi người đang có mấy máy chủ tự tạo. Không tính máy chủ đã xóa hay bị admin ẩn.
CREATE OR REPLACE FUNCTION public.spytify_server_counts(p_user_ids TEXT[])
RETURNS TABLE (user_id TEXT, owned INTEGER) LANGUAGE sql STABLE SET search_path = '' AS $$
    SELECT made.creator, count(*)::INTEGER
    FROM (
        SELECT COALESCE(reg.data->>'created_by', reg.data->>'owner_id', reg.sender_id) AS creator
        FROM (
            SELECT m.sender_id, public.spytify_parse_json(m.content) AS data
            FROM public.spytify_direct_messages m
            WHERE m.room_id = 'spytify_servers_registry'
              AND m.id LIKE 'srv\_reg\_%'
              AND m.id <> 'srv_reg_srv_spytify_official'
        ) reg
        WHERE reg.data->>'deleted' IS DISTINCT FROM 'true'
    ) made
    WHERE made.creator = ANY (p_user_ids)
    GROUP BY made.creator;
$$;

-- p_row là dòng của máy chủ mới trong sổ đăng ký, do API soạn sẵn.
CREATE OR REPLACE FUNCTION public.spytify_create_server(p_user_id TEXT, p_row JSONB, p_limit INTEGER)
RETURNS JSONB LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
    v_owned INTEGER;
BEGIN
    -- Hai yêu cầu tạo của cùng một người phải chờ nhau, nên không cùng lấy chỗ cuối được.
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('spytify_create_server:' || p_user_id, 0));

    v_owned := COALESCE((SELECT c.owned FROM public.spytify_server_counts(ARRAY[p_user_id]) c), 0);
    IF v_owned >= p_limit THEN
        RETURN jsonb_build_object('ok', false, 'code', 'SERVER_LIMIT_REACHED', 'owned', v_owned);
    END IF;

    -- Chỉ ghi đè dòng của máy chủ đã xóa, không đụng máy chủ đang dùng hay bị admin ẩn.
    INSERT INTO public.spytify_direct_messages AS m (
        id, room_id, sender_id, receiver_id, sender_username, sender_display_name, sender_avatar,
        content, created_at, sent_at
    )
    VALUES (
        p_row->>'id', 'spytify_servers_registry', p_user_id, p_row->>'receiver_id', p_row->>'sender_username',
        p_row->>'sender_display_name', p_row->>'sender_avatar', p_row->>'content', p_row->>'created_at', now()
    )
    ON CONFLICT (id) DO UPDATE
        SET sender_id = EXCLUDED.sender_id, sender_username = EXCLUDED.sender_username,
            sender_display_name = EXCLUDED.sender_display_name, sender_avatar = EXCLUDED.sender_avatar,
            content = EXCLUDED.content, created_at = EXCLUDED.created_at, sent_at = EXCLUDED.sent_at
        WHERE m.room_id = 'spytify_servers_registry'
          AND public.spytify_parse_json(m.content)->>'deleted' = 'true'
          AND public.spytify_parse_json(m.content)->>'moderated' IS DISTINCT FROM 'true';
    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', false, 'code', 'SERVER_EXISTS', 'owned', v_owned);
    END IF;
    RETURN jsonb_build_object('ok', true, 'owned', v_owned + 1);
END $$;

DO $$
DECLARE
    fn TEXT;
BEGIN
    FOREACH fn IN ARRAY ARRAY[
        'spytify_ai_consume(text, date, integer, integer)', 'spytify_ai_refund(text, date, integer)', 'spytify_ai_total(date)',
        'spytify_redeem_premium_code(text, text)', 'spytify_revoke_google_sessions(text)',
        'spytify_parse_json(text)', 'spytify_server_counts(text[])', 'spytify_create_server(text, jsonb, integer)'
    ] LOOP
        EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
        EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', fn);
    END LOOP;
END $$;

-- PostgREST đọc lại cấu trúc bảng ngay, không phải chờ.
NOTIFY pgrst, 'reload schema';
