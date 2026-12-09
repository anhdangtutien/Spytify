-- ============================================================================
-- SPYTIFY SECURITY HARDENING SQL (Supabase SQL Editor)
-- ============================================================================
-- Run STEP 1 IMMEDIATELY to eliminate reversible plaintext password exposure.
-- Run STEP 2 IMMEDIATELY AFTER setting `SUPABASE_SERVICE_ROLE_KEY` on Vercel
-- and redeploying (`api/account.js` handles all sensitive profile reads/writes).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- STEP 1 (RUN IMMEDIATELY): Drop reversible password_cipher column
-- ----------------------------------------------------------------------------
ALTER TABLE public.spytify_profiles DROP COLUMN IF EXISTS password_cipher;

-- ----------------------------------------------------------------------------
-- STEP 2 (RUN AFTER DEPLOYING VERCEL WITH SUPABASE_SERVICE_ROLE_KEY):
-- Lock public.spytify_profiles so anonymous / public clients can NEVER read
-- email, google_id, salt, password_hash, or two_factor_secret, and can NEVER
-- INSERT / UPDATE / DELETE arbitrary rows directly via PostgREST.
-- All account mutations & credential checks go through `/api/account` using
-- `SUPABASE_SERVICE_ROLE_KEY` (`service_role`).
-- ----------------------------------------------------------------------------
ALTER TABLE public.spytify_profiles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read-write for spytify_profiles" ON public.spytify_profiles;
DROP POLICY IF EXISTS "Public read safe profiles" ON public.spytify_profiles;

CREATE POLICY "Public read safe profiles"
  ON public.spytify_profiles
  FOR SELECT
  TO anon, authenticated
  USING (true);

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

-- ----------------------------------------------------------------------------
-- STEP 3 (OPTIONAL VERIFICATION QUERIES - run to confirm protection):
-- 1) Should FAIL with permission denied for column password_hash/salt/email:
--    SET LOCAL ROLE anon; SELECT password_hash, salt, two_factor_secret FROM public.spytify_profiles LIMIT 1;
-- 2) Should SUCCEED and return only public display fields:
--    SET LOCAL ROLE anon; SELECT id, username, display_name, avatar FROM public.spytify_profiles LIMIT 5;
-- ----------------------------------------------------------------------------
