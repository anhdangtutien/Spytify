-- ============================================================================
-- SPYTIFY SECURITY HARDENING SQL (PHASE 4: 2FA COLUMNS, LIBRARY RLS & LIVEKIT VAULT)
-- ============================================================================
-- Chạy script này trong Supabase SQL Editor SAU KHI Vercel đã deploy code mới
-- (có biến SUPABASE_SERVICE_ROLE_KEY trên Vercel).
-- Script dùng `DO $$ ... IF to_regclass(...)` nên an toàn, chạy lại nhiều lần không lỗi.
-- ============================================================================

-- 0) ĐẢM BẢO `spytify_profiles` CÓ ĐỦ CỘT 2FA (chỉ service_role đọc được nhờ RLS trước đó)
DO $$
BEGIN
  IF to_regclass('public.spytify_profiles') IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_enabled BOOLEAN NOT NULL DEFAULT false';
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_secret TEXT';
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_scope TEXT NOT NULL DEFAULT ''both''';
  END IF;
END $$;

-- 1) KHOÁ 3 BẢNG THƯ VIỆN NHẠC (`spytify_albums`, `spytify_favorites`, `spytify_history`):
-- Ngăn người giữ anon key ghi đè / xóa album, danh sách yêu thích hoặc lịch sử nghe nhạc
-- của tài khoản khác qua PostgREST công khai. Mọi đọc/ghi đi qua `/api/library` (`service_role`).
DO $$
DECLARE
  tbl text;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'public.spytify_albums',
    'public.spytify_favorites',
    'public.spytify_history'
  ]
  LOOP
    IF to_regclass(tbl) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', tbl);
      EXECUTE format('DROP POLICY IF EXISTS "Allow public read-write for spytify_albums" ON %s', tbl);
      EXECUTE format('DROP POLICY IF EXISTS "Allow public read-write for spytify_favorites" ON %s', tbl);
      EXECUTE format('DROP POLICY IF EXISTS "Allow public read-write for spytify_history" ON %s', tbl);
      EXECUTE format('DROP POLICY IF EXISTS "Allow public read-write" ON %s', tbl);
      EXECUTE format('DROP POLICY IF EXISTS "Allow all" ON %s', tbl);
      EXECUTE format('REVOKE ALL ON %s FROM anon, authenticated', tbl);
      EXECUTE format('GRANT ALL ON %s TO service_role', tbl);
    END IF;
  END LOOP;
END $$;

-- 2) TẠO & KHOÁ KÉT CHỨA NODE LIVEKIT KHÔNG GIỚI HẠN (`spytify_livekit_pools`):
-- Admin Dashboard thêm/xóa/bật/tắt 4–5–10+ node LiveKit SFU thông qua `/api/admin-config`.
-- Tuyệt đối chỉ `service_role` đọc/ghi được; `anon` và `authenticated` bị cấm hoàn toàn.
CREATE TABLE IF NOT EXISTS public.spytify_livekit_pools (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  url TEXT NOT NULL,
  api_key TEXT NOT NULL,
  api_secret TEXT NOT NULL,
  enabled BOOLEAN NOT NULL DEFAULT true,
  is_primary BOOLEAN NOT NULL DEFAULT false,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.spytify_livekit_pools ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.spytify_livekit_pools FROM anon, authenticated;
GRANT ALL ON public.spytify_livekit_pools TO service_role;
