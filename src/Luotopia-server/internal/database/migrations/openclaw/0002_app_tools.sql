CREATE TABLE IF NOT EXISTS openclaw_app_tools (
  user_id     TEXT NOT NULL,
  tool        TEXT NOT NULL,
  descriptor  JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at  TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (user_id, tool)
);

CREATE INDEX IF NOT EXISTS idx_openclaw_app_tools_user
  ON openclaw_app_tools(user_id, updated_at DESC);
