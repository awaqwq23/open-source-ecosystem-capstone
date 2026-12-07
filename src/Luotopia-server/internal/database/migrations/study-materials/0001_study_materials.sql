CREATE TABLE IF NOT EXISTS study_materials_courses (
  id TEXT PRIMARY KEY,
  category TEXT NOT NULL,
  name TEXT NOT NULL,
  path TEXT NOT NULL DEFAULT '',
  asset TEXT NOT NULL DEFAULT '',
  file_count INTEGER NOT NULL DEFAULT 0,
  total_bytes BIGINT NOT NULL DEFAULT 0,
  readme_text TEXT NOT NULL DEFAULT '',
  asset_updated_at TIMESTAMPTZ,
  asset_digest TEXT NOT NULL DEFAULT '',
  synced_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_study_materials_courses_category
  ON study_materials_courses(category, name);

CREATE TABLE IF NOT EXISTS study_materials_entries (
  course_id TEXT NOT NULL,
  path TEXT NOT NULL,
  parent TEXT NOT NULL DEFAULT '',
  name TEXT NOT NULL,
  is_dir BOOLEAN NOT NULL DEFAULT FALSE,
  size BIGINT NOT NULL DEFAULT 0,
  ext TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (course_id, path)
);

CREATE INDEX IF NOT EXISTS idx_study_materials_entries_parent
  ON study_materials_entries(course_id, parent, is_dir, name);

CREATE INDEX IF NOT EXISTS idx_study_materials_entries_name
  ON study_materials_entries(name);

CREATE TABLE IF NOT EXISTS study_materials_sync_state (
  id INTEGER PRIMARY KEY,
  last_sync_at TIMESTAMPTZ,
  last_ok_at TIMESTAMPTZ,
  last_error TEXT NOT NULL DEFAULT ''
);

INSERT INTO study_materials_sync_state (id) VALUES (1)
  ON CONFLICT (id) DO NOTHING;
