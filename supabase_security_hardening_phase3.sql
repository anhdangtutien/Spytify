-- ============================================================================
-- SPYTIFY SECURITY HARDENING SQL (PHASE 3: OTA CONFIG, DM, SERVER ROLES & CHAT)
-- ============================================================================
-- Chạy script này trong Supabase SQL Editor **SAU KHI** đã deploy bản v1.3.7
-- lên Vercel (với biến SUPABASE_SERVICE_ROLE_KEY đã được cấu hình trên Vercel).
-- Script dùng `DO $$ ... IF to_regclass(...)` nên an toàn, chạy lại nhiều lần không lỗi.
-- ============================================================================

-- 1) KHOÁ BẢNG CẤU HÌNH OTA (`app_remote_config`): CHỈ CHO ĐỌC, CẤM GHI CÔNG KHAI
DO $$
BEGIN
  IF to_regclass('public.app_remote_config') IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.app_remote_config ENABLE ROW LEVEL SECURITY';
    EXECUTE 'DROP POLICY IF EXISTS "Allow public read-write for app_remote_config" ON public.app_remote_config';
    EXECUTE 'DROP POLICY IF EXISTS "Allow all on app_remote_config" ON public.app_remote_config';
    EXECUTE 'DROP POLICY IF EXISTS "Public read app_remote_config" ON public.app_remote_config';

    EXECUTE 'REVOKE ALL ON public.app_remote_config FROM anon, authenticated';
    EXECUTE 'GRANT SELECT ON public.app_remote_config TO anon, authenticated';
    EXECUTE 'GRANT ALL ON public.app_remote_config TO service_role';

    EXECUTE 'CREATE POLICY "Public read app_remote_config" ON public.app_remote_config FOR SELECT TO anon, authenticated USING (true)';
  END IF;
END $$;

-- 2) KHOÁ BẢNG `spytify_direct_messages`:
-- Chặn hoàn toàn việc anon/authenticated đọc trộm DM, giả sender_id,
-- tự nâng quyền server (`srv_reg_*`) hoặc ghi đè OTA config (`remote_config_current`).
-- Mọi thao tác đọc/ghi DM & Server đi qua `/api/community` dùng `service_role`.
-- Client công khai chỉ được SELECT đúng dòng `id = ''remote_config_current''` để check OTA.
DO $$
BEGIN
  IF to_regclass('public.spytify_direct_messages') IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.spytify_direct_messages ENABLE ROW LEVEL SECURITY';
    EXECUTE 'DROP POLICY IF EXISTS "Allow public read-write for spytify_direct_messages" ON public.spytify_direct_messages';
    EXECUTE 'DROP POLICY IF EXISTS "Allow all for spytify_direct_messages" ON public.spytify_direct_messages';
    EXECUTE 'DROP POLICY IF EXISTS "Public read remote config only" ON public.spytify_direct_messages';

    EXECUTE 'REVOKE ALL ON public.spytify_direct_messages FROM anon, authenticated';
    EXECUTE 'GRANT SELECT (id, content, sent_at) ON public.spytify_direct_messages TO anon, authenticated';
    EXECUTE 'GRANT ALL ON public.spytify_direct_messages TO service_role';

    EXECUTE 'CREATE POLICY "Public read remote config only" ON public.spytify_direct_messages FOR SELECT TO anon, authenticated USING (id = ''remote_config_current'')';
  END IF;
END $$;

-- 3) KHOÁ CÁC BẢNG CỘNG ĐỒNG (`spytify_community_servers`, `spytify_community_messages`, `spytify_community_invites`):
-- Cấm tuyệt đối client anon/authenticated đọc hoặc sửa trực tiếp qua PostgREST.
-- Mọi truy vấn & phân quyền đều được kiểm tra phía máy chủ tại `/api/community` và `/api/livekit-token`.
DO $$
DECLARE
  tbl text;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'public.spytify_community_servers',
    'public.spytify_community_messages',
    'public.spytify_community_invites'
  ]
  LOOP
    IF to_regclass(tbl) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', tbl);
      EXECUTE format('DROP POLICY IF EXISTS "Allow public read-write" ON %s', tbl);
      EXECUTE format('DROP POLICY IF EXISTS "Allow all" ON %s', tbl);
      EXECUTE format('REVOKE ALL ON %s FROM anon, authenticated', tbl);
      EXECUTE format('GRANT ALL ON %s TO service_role', tbl);
    END IF;
  END LOOP;
END $$;
