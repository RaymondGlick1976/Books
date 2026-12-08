-- =============================================
-- SEND PORTAL - Migration
-- Run this in Supabase SQL Editor BEFORE deploying the code change.
-- Lets staff email a customer a direct link to their portal (a long-lived,
-- multi-use, revocable 'portal_access' token) and logs each send.
-- Safe to run more than once.
-- =============================================

-- Customers imported without a real email can be flagged so Send Portal skips them
ALTER TABLE customers ADD COLUMN IF NOT EXISTS email_is_placeholder BOOLEAN NOT NULL DEFAULT false;

-- auth_tokens: revocable, multi-open portal links
ALTER TABLE auth_tokens
  ADD COLUMN IF NOT EXISTS revoked_at     TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS last_opened_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS open_count     INTEGER NOT NULL DEFAULT 0;

ALTER TABLE auth_tokens DROP CONSTRAINT IF EXISTS auth_tokens_token_type_check;
ALTER TABLE auth_tokens
  ADD CONSTRAINT auth_tokens_token_type_check
  CHECK (token_type IN ('magic_link', 'session', 'portal_access'));

CREATE INDEX IF NOT EXISTS idx_auth_tokens_portal
  ON auth_tokens(customer_id, token_type)
  WHERE token_type = 'portal_access';

-- One row per delivery attempt
CREATE TABLE IF NOT EXISTS portal_sends (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  customer_id UUID NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
  token_id    UUID REFERENCES auth_tokens(id) ON DELETE SET NULL,
  channel     VARCHAR(10) NOT NULL CHECK (channel IN ('email','sms')),  -- only 'email' is used
  to_address  TEXT NOT NULL,
  status      VARCHAR(10) NOT NULL CHECK (status IN ('sent','failed')),
  error       TEXT,
  sent_by     UUID,
  created_at  TIMESTAMPTZ DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_portal_sends_customer ON portal_sends(customer_id, created_at DESC);

-- Same access rule as the rest of the staff tables
ALTER TABLE portal_sends ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS staff_full_access ON portal_sends;
CREATE POLICY staff_full_access ON portal_sends
  FOR ALL TO authenticated USING (is_staff()) WITH CHECK (is_staff());
GRANT SELECT, INSERT, UPDATE, DELETE ON portal_sends TO authenticated;
GRANT ALL ON portal_sends TO service_role;

-- Staff can read portal links to show their status on the customer page
DROP POLICY IF EXISTS staff_read_portal_tokens ON auth_tokens;
CREATE POLICY staff_read_portal_tokens ON auth_tokens
  FOR SELECT TO authenticated USING (is_staff() AND token_type = 'portal_access');
GRANT SELECT ON auth_tokens TO authenticated;
