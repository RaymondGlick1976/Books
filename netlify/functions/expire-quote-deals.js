// =============================================
// EXPIRE QUOTE DEALS - Daily cron
// When a deal's linked quote has passed its expiration date without being
// accepted, move the deal (jobs row) to the "Job Lost" stage.
// Only the deal is changed — the quote itself is left untouched.
// =============================================

const { createClient } = require('@supabase/supabase-js');

// Deals still in these (pre-sale) stages are eligible to be marked lost. These are stage
// automation keys, so they match the same stages in every pipeline.
const OPEN_KEYS = ['new-lead', 'quotes', 'no-response', 'quote-sent'];
// Quote statuses that mean "sent but never accepted"
const UNANSWERED_STATUSES = ['sent', 'viewed', 'expired'];
const LOST_KEY = 'job-lost';

exports.handler = async () => {
  const supabase = createClient(
    process.env.SUPABASE_URL,
    process.env.SUPABASE_SERVICE_ROLE_KEY
  );

  try {
    // Work out each pipeline's open stages and its Lost stage from the automation keys
    const { data: stageRows, error: stErr } = await supabase.from('job_stages').select('*');
    if (stErr) throw stErr;
    const keyOf = s => s.automation_key || s.stage_id;
    const pipeOf = s => s.pipeline_id || '';
    const OPEN_STAGES = (stageRows || []).filter(s => OPEN_KEYS.includes(keyOf(s))).map(s => s.stage_id);
    const lostByPipe = {};
    (stageRows || []).forEach(s => { if (keyOf(s) === LOST_KEY) lostByPipe[pipeOf(s)] = s; });
    const stageById = {};
    (stageRows || []).forEach(s => { stageById[s.stage_id] = s; });
    if (!OPEN_STAGES.length) return { statusCode: 200, body: JSON.stringify({ moved: 0 }) };

    const { data: deals, error } = await supabase
      .from('jobs')
      .select('id, name, stage, internal_notes, quote:quotes!jobs_quote_id_fkey(id, quote_number, status, expires_at)')
      .in('stage', OPEN_STAGES)
      .not('quote_id', 'is', null);
    if (error) throw error;

    const now = new Date();
    const expired = (deals || []).filter(d =>
      d.quote &&
      d.quote.expires_at &&
      new Date(d.quote.expires_at) < now &&
      UNANSWERED_STATUSES.includes(d.quote.status)
    );

    let moved = 0;
    for (const deal of expired) {
      // The Lost stage of the deal's OWN pipeline; never move a deal backwards
      const cur = stageById[deal.stage];
      const lost = cur ? lostByPipe[pipeOf(cur)] : null;
      if (!lost || (lost.sort_order ?? 0) <= (cur.sort_order ?? 0)) continue;
      const stamp = now.toLocaleDateString('en-US', { timeZone: 'America/New_York' });
      const note = `[${stamp}] Auto-moved to ${lost.label || 'Job Lost'}: quote ${deal.quote.quote_number || ''} expired ${new Date(deal.quote.expires_at).toLocaleDateString('en-US', { timeZone: 'America/New_York' })}.`.replace('  ', ' ');
      const { error: upErr } = await supabase
        .from('jobs')
        .update({
          stage: lost.stage_id,
          internal_notes: deal.internal_notes ? `${deal.internal_notes}\n${note}` : note,
          updated_at: now.toISOString()
        })
        .eq('id', deal.id)
        .eq('stage', deal.stage); // don't clobber a deal someone just moved
      if (upErr) console.error(`Failed to update deal ${deal.id}:`, upErr.message);
      else { moved++; console.log(`Moved "${deal.name}" (${deal.stage}) -> ${lost.stage_id}`); }
    }

    console.log(`expire-quote-deals: checked ${deals?.length || 0}, moved ${moved}`);
    return { statusCode: 200, body: JSON.stringify({ checked: deals?.length || 0, moved }) };
  } catch (err) {
    console.error('expire-quote-deals error:', err);
    return { statusCode: 500, body: JSON.stringify({ error: err.message }) };
  }
};
