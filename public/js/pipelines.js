// Pipeline picker + "put this quote/invoice in a pipeline" helper
// Used by the quote builder and the invoice editor. A deal's pipeline is the pipeline of its stage.
(function () {
  let cache = null;

  async function load(supabase) {
    if (cache) return cache;
    const [p, s] = await Promise.all([
      supabase.from('pipelines').select('*').order('sort_order').order('created_at'),
      supabase.from('job_stages').select('*').order('sort_order'),
    ]);
    const pipelines = p.error ? [] : (p.data || []);
    const stages = s.data || [];
    const def = (pipelines.find(x => x.is_default) || pipelines[0] || {}).id || null;
    stages.forEach(st => { st._pipeline = st.pipeline_id || def; });
    cache = { pipelines, stages, def };
    return cache;
  }

  // Find the deal already tied to this quote/invoice (or the one given)
  async function findDeal(supabase, { dealId, quoteId, invoiceId }) {
    if (dealId) {
      const { data } = await supabase.from('jobs').select('id, stage, quote_id, invoice_id').eq('id', dealId).maybeSingle();
      if (data) return data;
    }
    if (invoiceId) {
      const { data } = await supabase.from('jobs').select('id, stage, quote_id, invoice_id').eq('invoice_id', invoiceId).limit(1);
      if (data && data[0]) return data[0];
    }
    if (quoteId) {
      const { data } = await supabase.from('jobs').select('id, stage, quote_id, invoice_id').eq('quote_id', quoteId).limit(1);
      if (data && data[0]) return data[0];
    }
    return null;
  }

  // Fill a <select> with the pipelines; preselect the pipeline of the linked deal.
  // Returns the number of pipelines (0 = feature not set up, so nothing is required).
  async function initSelect(select, opts = {}) {
    const supabase = await app.waitForSupabase();
    const { pipelines, stages } = await load(supabase);
    const group = select.closest('.form-group');
    if (!pipelines.length) { if (group) group.style.display = 'none'; return 0; }
    select.innerHTML = '<option value="">Select pipeline...</option>' +
      pipelines.map(p => `<option value="${p.id}">${String(p.name).replace(/</g, '&lt;')}</option>`).join('');
    let chosen = '';
    const deal = await findDeal(supabase, opts);
    if (deal) chosen = (stages.find(s => s.stage_id === deal.stage) || {})._pipeline || '';
    if (!chosen && pipelines.length === 1) chosen = pipelines[0].id;
    select.value = chosen;
    return pipelines.length;
  }

  function stageFor(stages, pipelineId, preferSuffix) {
    const list = stages.filter(s => s._pipeline === pipelineId && s.is_active !== false);
    if (preferSuffix) {
      const hit = list.find(s => (s.automation_key || s.stage_id) === preferSuffix) || list.find(s => s.stage_id === preferSuffix || s.stage_id.endsWith('-' + preferSuffix));
      if (hit) return hit;
    }
    return list[0] || null;
  }

  // Make sure a deal for this quote/invoice sits in the chosen pipeline: create one, or move it
  // to the new pipeline's first stage when the pipeline changed. Returns the deal id.
  async function syncDeal({ pipelineId, dealId, quoteId, invoiceId, name, customerId, value, preferStage }) {
    if (!pipelineId) return null;
    const supabase = await app.waitForSupabase();
    const { stages } = await load(supabase);
    let deal = await findDeal(supabase, { dealId, quoteId, invoiceId });
    if (deal) {
      const patch = {};
      const cur = stages.find(s => s.stage_id === deal.stage);
      if (!cur || cur._pipeline !== pipelineId) {
        // Pipeline changed: the deal starts at the new pipeline's first stage
        const st = stageFor(stages, pipelineId, null);
        if (st) patch.stage = st.stage_id;
      }
      if (quoteId && !deal.quote_id) patch.quote_id = quoteId;
      if (invoiceId && !deal.invoice_id) patch.invoice_id = invoiceId;
      if (Object.keys(patch).length) {
        patch.updated_at = new Date().toISOString();
        const { error } = await supabase.from('jobs').update(patch).eq('id', deal.id);
        if (error) console.error('Pipeline update failed:', error);
      }
      return deal.id;
    }
    const st = stageFor(stages, pipelineId, preferStage);
    if (!st) return null;
    const row = { name: name || 'Untitled', customer_id: customerId || null, stage: st.stage_id, estimated_value: value || null };
    if (quoteId) row.quote_id = quoteId;
    if (invoiceId) row.invoice_id = invoiceId;
    const { data, error } = await supabase.from('jobs').insert([row]).select('id').single();
    if (error) { console.error('Could not add to pipeline:', error); showToast('Saved, but could not add it to the pipeline', 'error'); return null; }
    return data.id;
  }

  window.Pipelines = { initSelect, syncDeal };
})();
