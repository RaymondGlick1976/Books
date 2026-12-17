-- =============================================
-- Username + PIN sign-in
--  * app_users.username   - what each person types on the sign-in page (stored lowercase, unique)
--  * pin_failed_attempts / pin_locked_until - 15-minute lockout after 5 wrong PINs (pin-login function)
-- Safe to re-run.
-- =============================================
ALTER TABLE public.app_users ADD COLUMN IF NOT EXISTS username text;
ALTER TABLE public.app_users ADD COLUMN IF NOT EXISTS pin_failed_attempts integer NOT NULL DEFAULT 0;
ALTER TABLE public.app_users ADD COLUMN IF NOT EXISTS pin_locked_until timestamptz;
CREATE UNIQUE INDEX IF NOT EXISTS app_users_username_unique
  ON public.app_users (lower(username)) WHERE username IS NOT NULL;
