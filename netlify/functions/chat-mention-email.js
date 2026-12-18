// =============================================
// TEAM CHAT @MENTION EMAIL
// POST { message_id }  (Authorization: Bearer <Supabase access token>)
//
// When someone is @mentioned in Team Chat they get a to-do on their Today list (made in the
// browser, see notifyMentions in public/js/team-chat.js). This also emails each of them, at
// their "Email for sending" address (app_users.sender_email). People without one are skipped.
// Only a signed-in session can call it, and only for a message posted in the last 10 minutes,
// so an old note can't be used to send email again later.
// =============================================

const { getSupabase, success, error, handleCors, parseBody } = require('./utils');

const EMAIL_RE = /^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/;
const MAX_AGE_MS = 10 * 60 * 1000;

const esc = (s) => String(s == null ? '' : s)
  .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

exports.handler = async (event) => {
  const cors = handleCors(event);
  if (cors) return cors;
  if (event.httpMethod !== 'POST') return error('Method not allowed', 405);

  const token = String((event.headers && (event.headers.authorization || event.headers.Authorization)) || '')
    .replace(/^Bearer\s+/i, '').trim();
  if (!token) return error('Not signed in', 401);

  const { message_id: messageId } = parseBody(event);
  if (!/^[0-9a-f-]{36}$/i.test(String(messageId || ''))) return error('message_id required', 400);

  try {
    const admin = getSupabase();
    const { data: authData, error: authErr } = await admin.auth.getUser(token);
    if (authErr || !authData || !authData.user) return error('Not signed in', 401);

    const { data: msg, error: msgErr } = await admin.from('chat_messages')
      .select('id, user_id, user_name, body, mentions, created_at').eq('id', messageId).maybeSingle();
    if (msgErr) throw msgErr;
    if (!msg) return error('Message not found', 404);
    if (Date.now() - new Date(msg.created_at).getTime() > MAX_AGE_MS) return success({ sent: 0, skipped: 'too old' });

    const ids = (Array.isArray(msg.mentions) ? msg.mentions : []).filter(id => id && id !== msg.user_id);
    if (!ids.length) return success({ sent: 0 });

    const { data: people, error: pplErr } = await admin.from('app_users')
      .select('id, name, sender_email, is_active').in('id', ids);
    if (pplErr) throw pplErr;
    const recipients = (people || [])
      .filter(p => p.is_active !== false)
      .map(p => ({ name: p.name || '', email: String(p.sender_email || '').trim().toLowerCase() }))
      .filter(p => EMAIL_RE.test(p.email));
    if (!recipients.length) return success({ sent: 0, skipped: 'no email addresses' });

    if (!process.env.RESEND_API_KEY) {
      console.log('[chat-mention-email] RESEND_API_KEY not set; would email', recipients.map(r => r.email));
      return success({ sent: 0, skipped: 'email not configured' });
    }

    const { data: settings } = await admin.from('settings').select('value').eq('key', 'company').maybeSingle();
    const company = (settings && settings.value) || {};
    const fromEmail = company.from_email || company.email || process.env.FROM_EMAIL || 'noreply@homesteadcabinetdesign.com';
    const companyName = company.name || 'Homestead Cabinet Design';
    const siteUrl = (process.env.SITE_URL || 'https://hcdbooks.netlify.app').replace(/\/+$/, '');

    const author = msg.user_name || 'Someone';
    const body = String(msg.body || '').trim() || '(attachment)';
    const subject = `${author} tagged you in Team Chat`;

    let sent = 0;
    for (const r of recipients) {
      const html = `
        <div style="font-family: -apple-system, Segoe UI, Roboto, Arial, sans-serif; font-size: 15px; color: #1f2937; max-width: 560px;">
          <p>Hi ${esc(r.name.split(' ')[0] || 'there')},</p>
          <p><strong>${esc(author)}</strong> tagged you in Team Chat. It's on your Today list.</p>
          <blockquote style="margin: 16px 0; padding: 12px 16px; background: #f3f4f6; border-left: 4px solid #4d6b2f; white-space: pre-wrap;">${esc(body)}</blockquote>
          <p>
            <a href="${siteUrl}/admin/today.html" style="display: inline-block; padding: 10px 18px; background: #4d6b2f; color: #fff; text-decoration: none; border-radius: 6px;">Open my Today list</a>
            &nbsp; <a href="${siteUrl}/admin/team-chat.html">Open Team Chat</a>
          </p>
          <p style="color: #6b7280; font-size: 13px;">${esc(companyName)}</p>
        </div>`;
      const text = `${author} tagged you in Team Chat. It's on your Today list.\n\n"${body}"\n\nToday list: ${siteUrl}/admin/today.html\nTeam Chat: ${siteUrl}/admin/team-chat.html`;
      try {
        const res = await fetch('https://api.resend.com/emails', {
          method: 'POST',
          headers: { 'Authorization': `Bearer ${process.env.RESEND_API_KEY}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({ from: `${companyName} <${fromEmail}>`, to: r.email, subject, html, text })
        });
        if (res.ok) sent++;
        else console.error('[chat-mention-email] Resend refused', r.email, await res.text().catch(() => ''));
      } catch (err) {
        console.error('[chat-mention-email] send failed', r.email, err);
      }
    }
    return success({ sent });
  } catch (err) {
    console.error('[chat-mention-email] error:', err);
    return error('Could not send mention emails', 500);
  }
};
