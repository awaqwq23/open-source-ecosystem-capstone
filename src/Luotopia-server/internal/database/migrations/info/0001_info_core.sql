CREATE TABLE IF NOT EXISTS info_sources (
  id TEXT PRIMARY KEY,
  origin TEXT NOT NULL DEFAULT 'community',
  visibility TEXT NOT NULL DEFAULT 'public',
  owner_user_id TEXT REFERENCES auth_users(id) ON DELETE CASCADE,
  platform TEXT NOT NULL,
  strategy TEXT NOT NULL,
  external_id TEXT NOT NULL,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  author TEXT NOT NULL DEFAULT '',
  license TEXT NOT NULL DEFAULT '',
  website_url TEXT NOT NULL DEFAULT '',
  icon TEXT NOT NULL DEFAULT '',
  tags JSONB NOT NULL DEFAULT '[]'::jsonb,
  definition JSONB NOT NULL DEFAULT '{}'::jsonb,
  definition_hash TEXT NOT NULL DEFAULT '',
  enabled BOOLEAN NOT NULL DEFAULT TRUE,
  fetch_interval_seconds INTEGER NOT NULL DEFAULT 3600,
  next_fetch_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  cursor TEXT NOT NULL DEFAULT '',
  last_fetched_at TIMESTAMPTZ,
  last_success_at TIMESTAMPTZ,
  last_error TEXT NOT NULL DEFAULT '',
  consecutive_failures INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_info_sources_public_identity
  ON info_sources (platform, external_id)
  WHERE visibility = 'public';

CREATE INDEX IF NOT EXISTS idx_info_sources_due
  ON info_sources (next_fetch_at)
  WHERE enabled = TRUE;

CREATE TABLE IF NOT EXISTS info_articles (
  id BIGSERIAL PRIMARY KEY,
  source_id TEXT NOT NULL REFERENCES info_sources(id) ON DELETE CASCADE,
  guid TEXT NOT NULL,
  title TEXT NOT NULL,
  link TEXT NOT NULL DEFAULT '',
  author TEXT NOT NULL DEFAULT '',
  summary TEXT NOT NULL DEFAULT '',
  content_html TEXT NOT NULL DEFAULT '',
  content_text TEXT NOT NULL DEFAULT '',
  cover_url TEXT NOT NULL DEFAULT '',
  images JSONB NOT NULL DEFAULT '[]'::jsonb,
  categories JSONB NOT NULL DEFAULT '[]'::jsonb,
  published_at TIMESTAMPTZ NOT NULL,
  fetched_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  platform_extra JSONB NOT NULL DEFAULT '{}'::jsonb,
  UNIQUE (source_id, guid)
);

CREATE INDEX IF NOT EXISTS idx_info_articles_source_time
  ON info_articles (source_id, published_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS idx_info_articles_time
  ON info_articles (published_at DESC, id DESC);

CREATE TABLE IF NOT EXISTS info_fetch_runs (
  id BIGSERIAL PRIMARY KEY,
  source_id TEXT NOT NULL REFERENCES info_sources(id) ON DELETE CASCADE,
  trigger TEXT NOT NULL DEFAULT 'schedule',
  status TEXT NOT NULL DEFAULT 'running',
  items_fetched INTEGER NOT NULL DEFAULT 0,
  items_new INTEGER NOT NULL DEFAULT 0,
  error TEXT NOT NULL DEFAULT '',
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  finished_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_info_fetch_runs_source_time
  ON info_fetch_runs (source_id, started_at DESC);
