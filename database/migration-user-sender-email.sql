-- Per-user sending email.
-- Quotes, invoices and other customer emails a user sends go out from this address and are CC'd to it.
-- When blank, they go from the company email as before.
ALTER TABLE app_users ADD COLUMN IF NOT EXISTS sender_email TEXT;
