// =============================================
// ESTIMATE VISIT REQUEST - customer asks for an in-home consultation from an estimate
// (quote_type 'ballpark'). No calendar booking: the office is emailed and follows up by
// phone or email to set a time. No login: the quote's access token identifies the quote.
// =============================================

const { getSupabase, success, error, handleCors, parseBody } = require('./utils');

const MARKER = 'Customer requested an in-home consultation';

exports.handler = async (event) => {
  const corsResponse = handleCors(event);
  if (corsResponse) return corsResponse;
  if (event.httpMethod !== 'POST') return error('Method not allowed', 405);

  const { token, note } = parseBody(event);
  if (!token) return error('Access token required', 400);

  const supabase = getSupabase();
  try {
    const { data: quote } = await supabase
      .from('quotes')
      .select('id, quote_number, title, quote_type, status, total, total_low, total_high, customer_id, internal_notes, customers(name, email, phone, address, city, state, zip)')
      .eq('access_token', token)
      .maybeSingle();
    if (!quote) return error('Invalid access token', 401);
    if (quote.quote_type !== 'ballpark') return error('This quote is not an estimate', 400);

    // Already requested: don't email the office again
    if ((quote.internal_notes || '').includes(MARKER)) return success({ requested: true, already: true });

    const when = new Date().toLocaleString('en-US', { timeZone: 'America/New_York' });
    const cleanNote = typeof note === 'string' ? note.trim().slice(0, 1000) : '';
    const internal = `${quote.internal_notes ? quote.internal_notes + '\n\n' : ''}${MARKER} on ${when}.${cleanNote ? '\nTheir note: ' + cleanNote : ''}`;
    await supabase.from('quotes').update({ internal_notes: internal, updated_at: new Date().toISOString() }).eq('id', quote.id);

    // Move the deal to the stage the booking form picked for consultation requests
    // (Booking Forms → calculator → "When they request a consultation, move the deal to").
    // The deal row keeps its tags; the form's lead tags are added back in case any were removed.
    let movedTo = null;
    try {
      const { data: deal } = await supabase.from('jobs').select('id, stage, tags').eq('quote_id', quote.id).limit(1).maybeSingle();
      if (deal) {
        const { data: sub } = await supabase.from('booking_submissions').select('form_id').eq('deal_id', deal.id).limit(1).maybeSingle();
        const { data: form } = sub && sub.form_id
          ? await supabase.from('booking_forms').select('calculator, lead_tags').eq('id', sub.form_id).maybeSingle()
          : { data: null };
        const target = form && form.calculator && form.calculator.estimate && form.calculator.estimate.request_stage;
        if (target && target !== deal.stage) {
          const { data: stage } = await supabase.from('job_stages').select('stage_id, label').eq('stage_id', target).maybeSingle();
          if (stage) {
            const update = { stage: stage.stage_id, updated_at: new Date().toISOString() };
            const formTags = Array.isArray(form.lead_tags) ? form.lead_tags : [];
            if (formTags.length) update.tags = [...new Set([...(Array.isArray(deal.tags) ? deal.tags : []), ...formTags])];
            const { error: moveErr } = await supabase.from('jobs').update(update).eq('id', deal.id);
            if (moveErr) throw moveErr;
            movedTo = stage.label || stage.stage_id;
          }
        }
      }
    } catch (moveErr) {
      console.error('[estimate-visit-request] could not move the deal:', moveErr);
    }

    // Email the office
    const [{ data: companySettings }] = await Promise.all([
      supabase.from('settings').select('value').eq('key', 'company').maybeSingle()
    ]);
    const company = companySettings?.value || {};
    const notificationEmail = company.notification_email || company.email || process.env.ADMIN_EMAIL;
    if (!notificationEmail) {
      console.log('[estimate-visit-request] No notification email configured');
      return success({ requested: true });
    }
    const c = quote.customers || {};
    const money = (n) => `$${(parseFloat(n) || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
    const range = quote.total_low != null && quote.total_high != null && quote.total_low !== quote.total_high
      ? `${money(quote.total_low)} - ${money(quote.total_high)}` : money(quote.total);
    const quoteLabel = quote.quote_number ? `#${quote.quote_number}` : quote.id;
    const companyName = company.name || 'Homestead Cabinet Design';
    const fromEmail = company.from_email || company.email || process.env.FROM_EMAIL || 'noreply@homesteadcabinetdesign.com';
    const siteUrl = (process.env.SITE_URL || 'https://hcdbooks.netlify.app').replace(/\/+$/, '');

    const subject = `🏠 In-Home Consultation Request: ${c.name || 'Customer'} - ${quoteLabel}`;
    let body = `A customer asked for an in-home consultation from their online estimate.\nCall or email them to set up a time.\n\n`;
    body += `=== Customer ===\nName: ${c.name || 'Not provided'}\nPhone: ${c.phone || 'Not provided'}\nEmail: ${c.email || 'Not provided'}\n`;
    if (c.address) body += `Address: ${c.address}${c.city ? ', ' + c.city : ''}${c.state ? ', ' + c.state : ''} ${c.zip || ''}\n`;
    if (cleanNote) body += `\n=== Their note ===\n${cleanNote}\n`;
    body += `\n=== Estimate ===\nQuote: ${quoteLabel}${quote.title ? ' - ' + quote.title : ''}\nEstimate: ${range}\n`;
    if (movedTo) body += `\nThe deal was moved to "${movedTo}".\n`;
    body += `\nRequested: ${when}\n\n---\nView the quote: ${siteUrl}/admin/quote-detail.html?id=${quote.id}`;

    let status = 'sent', emailError = null;
    if (process.env.RESEND_API_KEY) {
      const res = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: { 'Authorization': `Bearer ${process.env.RESEND_API_KEY}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ from: `${companyName} <${fromEmail}>`, to: [notificationEmail], subject, text: body })
      });
      if (!res.ok) { status = 'failed'; emailError = await res.text(); }
    } else if (process.env.SENDGRID_API_KEY) {
      const res = await fetch('https://api.sendgrid.com/v3/mail/send', {
        method: 'POST',
        headers: { 'Authorization': `Bearer ${process.env.SENDGRID_API_KEY}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          personalizations: [{ to: [{ email: notificationEmail }] }],
          from: { email: fromEmail, name: companyName },
          subject,
          content: [{ type: 'text/plain', value: body }]
        })
      });
      if (!(res.ok || res.status === 202)) { status = 'failed'; emailError = await res.text(); }
    } else {
      status = 'failed'; emailError = 'No email provider configured';
    }
    if (emailError) console.error('[estimate-visit-request] email failed:', emailError);

    try {
      await supabase.from('email_logs').insert({
        customer_id: quote.customer_id, to_email: notificationEmail, subject, body,
        status, error_message: emailError, email_type: 'consultation_request_notification'
      });
    } catch (logErr) { console.error('[estimate-visit-request] log failed:', logErr); }

    return success({ requested: true });
  } catch (err) {
    console.error('[estimate-visit-request] error:', err);
    return error('Could not send your request. Please call or email us.', 500);
  }
};
