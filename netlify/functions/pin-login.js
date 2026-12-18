// =============================================
// PIN LOGIN (public endpoint - nobody is signed in yet)
// POST { username, pin }  →  { access_token, refresh_token, member }
//
// HCD Books has one shared Supabase login behind the scenes; each person is an app_users row
// with a username and PIN. This checks the username + PIN on the server (with a lockout after
// repeated wrong PINs) and only then opens the shared login, so nobody needs its email or
// password any more. The shared login is STAFF_AUTH_EMAIL if set, otherwise the only login
// in Supabase Auth.
// =============================================

const crypto = require('crypto');
const { createClient } = require('@supabase/supabase-js');
const { getSupabase, success, error, handleCors, parseBody } = require('./utils');

const BAD = 'Incorrect username or PIN.';
const MAX_ATTEMPTS = 5;
const LOCK_MINUTES = 15;
const USERNAME_RE = /^[a-z0-9][a-z0-9._-]{2,29}$/;

function samePin(a, b) {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}

async function sharedLoginEmail(admin) {
  if (process.env.STAFF_AUTH_EMAIL) return process.env.STAFF_AUTH_EMAIL.trim();
  const { data, error: listErr } = await admin.auth.admin.listUsers({ page: 1, perPage: 2 });
  if (listErr) throw listErr;
  const users = (data && data.users) || [];
  if (users.length !== 1) throw new Error('Set STAFF_AUTH_EMAIL in Netlify: there is more than one Supabase login');
  return users[0].email;
}

exports.handler = async (event) => {
  const cors = handleCors(event);
  if (cors) return cors;
  if (event.httpMethod !== 'POST') return error('Method not allowed', 405);

  const body = parseBody(event);
  const username = String(body.username || '').trim().toLowerCase();
  const pin = String(body.pin || '').trim();
  // Why a sign-in was refused goes to the function log (never the PIN itself)
  // Say plainly what is wrong (a small team's own app: the 5-try lockout still guards the PINs)
  const refuse = (why, msg) => { console.warn(`[pin-login] refused "${username.slice(0, 40)}": ${why}`); return error(msg || BAD, 401); };
  if (!USERNAME_RE.test(username)) return refuse('username not in the allowed format', 'Usernames are 3–30 letters or numbers with no spaces (dot, dash and underscore are fine).');
  if (!/^\d{4,10}$/.test(pin)) return refuse(`PIN is not 4-10 digits (length ${pin.length})`, 'Your PIN is 4 to 10 digits, numbers only.');

  try {
    const admin = getSupabase();
    // Match the username ignoring capitals and stray spaces, however it was saved (Settings, setup or SQL)
    const { data: rows, error: findErr } = await admin.from('app_users')
      .select('*, app_roles(*)').not('username', 'is', null);
    if (findErr) throw findErr;
    const row = (rows || []).find(r => String(r.username).trim().toLowerCase() === username);
    if (!row) return refuse('no team member has this username', `No one has the username "${username}" yet. If you haven't chosen one, tap "No username yet? Set one up" below.`);
    if (row.is_active === false) return refuse('team member is inactive', 'This team member is turned off in Settings > Team.');

    if (row.pin_locked_until && new Date(row.pin_locked_until) > new Date()) {
      return error(`Too many wrong tries. Try again in ${LOCK_MINUTES} minutes, or ask your admin to reset your PIN.`, 429);
    }

    if (!samePin(row.pin, pin)) {
      const attempts = (row.pin_failed_attempts || 0) + 1;
      const lock = attempts >= MAX_ATTEMPTS;
      await admin.from('app_users').update({
        pin_failed_attempts: lock ? 0 : attempts,
        pin_locked_until: lock ? new Date(Date.now() + LOCK_MINUTES * 60 * 1000).toISOString() : null
      }).eq('id', row.id);
      return refuse(`wrong PIN (try ${attempts})`, lock ? `Wrong PIN. Too many wrong tries: wait ${LOCK_MINUTES} minutes or ask your admin to reset your PIN.` : `Wrong PIN. ${MAX_ATTEMPTS - attempts} ${MAX_ATTEMPTS - attempts === 1 ? 'try' : 'tries'} left before a ${LOCK_MINUTES}-minute lockout.`);
    }

    // Open the shared login without its password: a one-time link made and used right here
    const email = await sharedLoginEmail(admin);
    const { data: link, error: linkErr } = await admin.auth.admin.generateLink({ type: 'magiclink', email });
    if (linkErr || !link?.properties?.hashed_token) throw linkErr || new Error('No sign-in link');
    const anon = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_ANON_KEY, {
      auth: { persistSession: false, autoRefreshToken: false }
    });
    const { data: otp, error: otpErr } = await anon.auth.verifyOtp({ token_hash: link.properties.hashed_token, type: 'magiclink' });
    if (otpErr || !otp?.session) throw otpErr || new Error('No session');

    await admin.from('app_users').update({
      pin_failed_attempts: 0, pin_locked_until: null, last_login: new Date().toISOString()
    }).eq('id', row.id);

    const { pin: _omit, pin_failed_attempts, pin_locked_until, ...member } = row;
    return success({
      access_token: otp.session.access_token,
      refresh_token: otp.session.refresh_token,
      member
    });
  } catch (err) {
    console.error('[pin-login] error:', err);
    return error('Sign-in failed. Please try again.', 500);
  }
};
