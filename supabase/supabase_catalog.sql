-- Spytify private music catalog (metadata in Postgres, audio in a private Storage bucket).
-- Run after supabase/schema.sql. Safe to re-run.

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
  'spytify-catalog-audio',
  'spytify-catalog-audio',
  false,
  104857600,
  ARRAY[
    'audio/mpeg','audio/mp3','audio/mp4','audio/x-m4a','audio/aac',
    'audio/flac','audio/x-flac','audio/wav','audio/x-wav','audio/ogg',
    'audio/opus','audio/webm','video/mp4','video/webm'
  ]
)
ON CONFLICT (id) DO UPDATE
  SET public = false,
      file_size_limit = 104857600,
      allowed_mime_types = EXCLUDED.allowed_mime_types;
