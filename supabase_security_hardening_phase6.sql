-- ============================================================================
-- SPYTIFY SECURITY HARDENING SQL (PHASE 6: AUTH VERSIONING & STORAGE POLICIES)
-- ============================================================================
-- Run this after deploying the v1.4.6 API. It is safe to run more than once.
-- R2 is the primary media store. Supabase Storage is only a fallback for
-- Supabase-authenticated clients; anonymous upload/read access is removed.
-- ============================================================================

-- 0) Session revocation + 2FA columns used by v1.4.6 auth.
DO $$
BEGIN
  IF to_regclass('public.spytify_profiles') IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS token_version INTEGER NOT NULL DEFAULT 1';
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_enabled BOOLEAN NOT NULL DEFAULT false';
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_secret TEXT';
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS two_factor_scope TEXT NOT NULL DEFAULT ''both''';
  END IF;
END $$;

-- 1) Storage: remove anonymous access; keep chat media for authenticated users.
DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'REVOKE USAGE ON SCHEMA storage FROM anon';
    EXECUTE 'GRANT USAGE ON SCHEMA storage TO authenticated';
    EXECUTE 'REVOKE SELECT, INSERT ON storage.objects FROM anon';
    EXECUTE 'GRANT SELECT, INSERT ON storage.objects TO authenticated';

    EXECUTE 'DROP POLICY IF EXISTS "Spytify chat files read" ON storage.objects';
    EXECUTE 'DROP POLICY IF EXISTS "Spytify chat files upload" ON storage.objects';
    EXECUTE 'DROP POLICY IF EXISTS "Spytify chat images read" ON storage.objects';
    EXECUTE 'DROP POLICY IF EXISTS "Spytify chat images upload" ON storage.objects';

    EXECUTE 'CREATE POLICY "Spytify chat files read" ON storage.objects FOR SELECT TO authenticated USING (bucket_id = ''spytify-chat-files'')';
    EXECUTE 'CREATE POLICY "Spytify chat files upload" ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = ''spytify-chat-files'')';
    EXECUTE 'CREATE POLICY "Spytify chat images read" ON storage.objects FOR SELECT TO authenticated USING (bucket_id = ''spytify-chat-images'')';
    EXECUTE 'CREATE POLICY "Spytify chat images upload" ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = ''spytify-chat-images'')';
  END IF;
END $$;

-- 2) Verification: these should fail for an anonymous role.
--    SET LOCAL ROLE anon;
--    SELECT * FROM storage.objects LIMIT 1;
--    SELECT password_hash, salt, two_factor_secret FROM public.spytify_profiles LIMIT 1;
