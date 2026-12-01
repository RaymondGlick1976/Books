-- =============================================
-- TEAM CHAT - Migration
-- Run this in Supabase SQL Editor BEFORE deploying the code change
-- =============================================

-- 1. Messages. job_id is optional: set when a note is posted from a deal
--    (or tagged to one from the Team Chat page).
CREATE TABLE IF NOT EXISTS chat_messages (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID REFERENCES app_users(id) ON DELETE SET NULL,
  user_name   TEXT NOT NULL,                       -- kept so the name survives if the user is removed
  body        TEXT NOT NULL DEFAULT '',
  job_id      UUID REFERENCES jobs(id) ON DELETE SET NULL,
  attachments JSONB NOT NULL DEFAULT '[]'::jsonb,  -- [{ name, url, path, size, type }]
  mentions    UUID[] NOT NULL DEFAULT '{}',        -- app_users.id of everyone @mentioned
  alerted_at  TIMESTAMPTZ,                         -- set once text alerts have gone out
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_chat_messages_created_at ON chat_messages(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_chat_messages_job_id ON chat_messages(job_id);

-- 2. One row per user: when they last looked at Team Chat (drives the unread badge)
CREATE TABLE IF NOT EXISTS chat_reads (
  user_id      UUID PRIMARY KEY REFERENCES app_users(id) ON DELETE CASCADE,
  last_read_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Same access rule as the rest of the staff tables
ALTER TABLE chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE chat_reads    ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS staff_full_access ON chat_messages;
CREATE POLICY staff_full_access ON chat_messages
  FOR ALL TO authenticated USING (is_staff()) WITH CHECK (is_staff());

DROP POLICY IF EXISTS staff_full_access ON chat_reads;
CREATE POLICY staff_full_access ON chat_reads
  FOR ALL TO authenticated USING (is_staff()) WITH CHECK (is_staff());

GRANT SELECT, INSERT, UPDATE, DELETE ON chat_messages, chat_reads TO authenticated;
GRANT ALL ON chat_messages, chat_reads TO service_role;

-- 4. Where to text a user when they are @mentioned (set in Settings > Users)
ALTER TABLE app_users ADD COLUMN IF NOT EXISTS phone TEXT;
ALTER TABLE app_users ADD COLUMN IF NOT EXISTS chat_text_alerts BOOLEAN DEFAULT true;
