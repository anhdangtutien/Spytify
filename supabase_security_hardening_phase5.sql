-- Phase 5 Security Hardening: Per-user session token_version for instant revocation
-- Run once in Supabase SQL Editor.

DO $$
BEGIN
  IF to_regclass('public.spytify_profiles') IS NOT NULL THEN
    EXECUTE 'ALTER TABLE public.spytify_profiles ADD COLUMN IF NOT EXISTS token_version INTEGER NOT NULL DEFAULT 1';
  END IF;
END $$;
