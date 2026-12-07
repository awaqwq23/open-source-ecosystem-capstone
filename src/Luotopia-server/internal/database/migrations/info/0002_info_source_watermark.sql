ALTER TABLE info_sources
  ADD COLUMN IF NOT EXISTS last_item_published_at TIMESTAMPTZ;
