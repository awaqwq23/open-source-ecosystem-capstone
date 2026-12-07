CREATE TABLE IF NOT EXISTS openclaw_whu_sessions (
  user_id       TEXT PRIMARY KEY,
  ciphertext    BYTEA NOT NULL,
  device_id     TEXT NOT NULL DEFAULT '',
  scopes        TEXT NOT NULL DEFAULT '[]',
  issued_at     TIMESTAMPTZ NOT NULL,
  expires_at    TIMESTAMPTZ NOT NULL,
  updated_at    TIMESTAMPTZ NOT NULL
);

CREATE TABLE IF NOT EXISTS openclaw_token_events (
  id          BIGSERIAL PRIMARY KEY,
  user_id     TEXT NOT NULL,
  action      TEXT NOT NULL,
  device_id   TEXT NOT NULL DEFAULT '',
  detail      JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_openclaw_token_events_user
  ON openclaw_token_events(user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS openclaw_tool_calls (
  id           BIGSERIAL PRIMARY KEY,
  user_id      TEXT NOT NULL,
  tool         TEXT NOT NULL,
  status       TEXT NOT NULL,
  error_code   TEXT NOT NULL DEFAULT '',
  duration_ms  INTEGER NOT NULL DEFAULT 0,
  detail       JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_openclaw_tool_calls_user
  ON openclaw_tool_calls(user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS openclaw_conversations (
  id          TEXT PRIMARY KEY,
  user_id     TEXT NOT NULL,
  title       TEXT NOT NULL DEFAULT '',
  created_at  TIMESTAMPTZ NOT NULL,
  updated_at  TIMESTAMPTZ NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_openclaw_conversations_user
  ON openclaw_conversations(user_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS openclaw_messages (
  id               TEXT PRIMARY KEY,
  conversation_id  TEXT NOT NULL REFERENCES openclaw_conversations(id) ON DELETE CASCADE,
  seq              BIGSERIAL NOT NULL,
  role             TEXT NOT NULL,
  content          JSONB NOT NULL DEFAULT '{}'::jsonb,
  run_id           TEXT NOT NULL DEFAULT '',
  tool_call_id     TEXT NOT NULL DEFAULT '',
  dispatched_at    TIMESTAMPTZ,
  created_at       TIMESTAMPTZ NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_openclaw_messages_conv_seq
  ON openclaw_messages(conversation_id, seq);

CREATE INDEX IF NOT EXISTS idx_openclaw_messages_pending
  ON openclaw_messages(seq)
  WHERE dispatched_at IS NULL AND role = 'user';

CREATE UNIQUE INDEX IF NOT EXISTS idx_openclaw_messages_tool_call
  ON openclaw_messages(conversation_id, tool_call_id)
  WHERE tool_call_id <> '';

CREATE TABLE IF NOT EXISTS openclaw_sender_links (
  user_id     TEXT PRIMARY KEY,
  sender      TEXT NOT NULL UNIQUE,
  status      TEXT NOT NULL,
  linked_at   TIMESTAMPTZ NOT NULL,
  revoked_at  TIMESTAMPTZ
);
