-- Per-user quote email.
-- Quotes a user sends go out from this address and are CC'd to it.
-- When blank, quotes go from the company email as before.
ALTER TABLE app_users ADD COLUMN IF NOT EXISTS sender_email TEXT;
