// Turn a booking form's internal price calculator into a quote.
// Called by booking-submit.js after the customer and deal exist. Never throws:
// a quote problem must not stop the lead from being saved.
//
// Each calculator line becomes one quote line: the linked Library item's name,
// description and photo (or the line label), qty 1, price = the line's amount.
// Lines that come to $0 are left off. The math is kept in the quote's internal notes.
// With calculator.single_line on, the quote gets one line instead: wording picked by the
// customer's answers (e.g. "Refinish oak cabinets" + a short description), price = the total.
// With calculator.estimate on, the quote is an estimate (quote_type 'ballpark'): a price range of
// ± estimate.range, and the customer page offers "Request My In-Home Consultation" instead of Accept & Pay.
const FormCalculator = require('../../public/js/form-calculator.js');

const money = (n) => new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' }).format(n || 0);

async function createQuoteFromForm(supabase, { form, customerId, deal, answers, customerName }) {
  try {
    const calc = form && form.calculator;
    if (!calc || calc.create_quote === false || !FormCalculator.hasFormula(calc)) return null;

    const { data: questions } = await supabase
      .from('booking_form_questions')
      .select('id, prompt, field_type, choice_values, sort_order')
      .eq('form_id', form.id)
      .order('sort_order');
    const result = FormCalculator.evaluate(calc, questions || [], answers || {});
    const lines = result.lines.filter(l => Math.round(l.amount * 100) !== 0);
    if (!lines.length) return null;

    // Library items the lines point at
    const itemIds = [...new Set(lines.map(l => l.item_id).filter(Boolean))];
    const items = {};
    if (itemIds.length) {
      const { data } = await supabase.from('items_catalog').select('id, name, description, photo_url, is_taxable').in('id', itemIds);
      (data || []).forEach(i => { items[i.id] = i; });
    }

    // Quote defaults from Settings → Quotes and the default terms
    const [{ data: qs }, { data: terms }] = await Promise.all([
      supabase.from('settings').select('value').eq('key', 'quotes').maybeSingle(),
      supabase.from('settings').select('value').eq('key', 'terms_and_conditions').maybeSingle()
    ]);
    const qset = (qs && qs.value) || {};
    const taxRate = (Number.isFinite(Number(qset.default_tax_rate)) ? Number(qset.default_tax_rate) : 6.25) / 100;
    const validDays = parseInt(qset.default_valid_days) || 30;
    const deposit = Number.isFinite(Number(qset.default_deposit)) ? Number(qset.default_deposit) : 50;

    let lineRows = lines.map((l, i) => {
      const item = l.item_id ? items[l.item_id] : null;
      const amount = Math.round((l.op === '-' ? -l.amount : l.amount) * 100) / 100;
      return {
        catalog_item_id: item ? item.id : null,
        description: (item && item.name) || l.label || `Item ${i + 1}`,
        details: (item && item.description) || null,
        quantity: 1,
        unit_price: amount,
        line_total: amount,
        line_total_low: amount,
        line_total_high: amount,
        is_range_pricing: false,
        photo_url: (item && item.photo_url) || null,
        is_optional: false,
        is_taxable: item ? item.is_taxable !== false : true,
        sort_order: i,
        attribute_selections: [],
        base_price: amount
      };
    });
    let single = FormCalculator.singleLineText(calc, questions || [], answers || {});
    // An estimate is always one line at the total, so the price range covers the whole job.
    // Without wording set up, the line uses the quote title.
    if ((!single || !single.title) && calc.estimate && calc.estimate.enabled && lineRows.length > 1) {
      single = { title: calc.quote_title || form.header_title || form.name || 'Estimate', details: (single && single.details) || '' };
    }
    if (single && single.title) {
      const amount = Math.round(lineRows.reduce((s, r) => s + r.line_total, 0) * 100) / 100;
      lineRows = [{
        catalog_item_id: null,
        description: single.title,
        details: single.details || null,
        quantity: 1,
        unit_price: amount,
        line_total: amount,
        line_total_low: amount,
        line_total_high: amount,
        is_range_pricing: false,
        photo_url: null,
        is_optional: false,
        is_taxable: lineRows.some(r => r.is_taxable),
        sort_order: 0,
        attribute_selections: [],
        base_price: amount
      }];
    }
    // Estimate mode: show a price range (± the set amount, on the first line) and let the customer
    // request an in-home consultation instead of accepting/paying. Saved as quote_type 'ballpark'.
    const est = calc.estimate && calc.estimate.enabled ? calc.estimate : null;
    if (est) {
      const spread = Math.max(0, Number(est.range) || 0);
      const r = lineRows[0];
      r.is_range_pricing = spread > 0;
      r.line_total_low = Math.max(0, Math.round((r.line_total - spread) * 100) / 100);
      r.line_total_high = Math.round((r.line_total + spread) * 100) / 100;
    }
    const round2 = (n) => Math.round(n * 100) / 100;
    const sum = (key, onlyTaxable) => lineRows.filter(r => !onlyTaxable || r.is_taxable).reduce((s, r) => s + r[key], 0);
    const subtotal = round2(sum('line_total'));
    const subtotalLow = round2(sum('line_total_low'));
    const subtotalHigh = round2(sum('line_total_high'));
    const taxAmount = round2(Math.max(0, sum('line_total', true)) * taxRate);
    const total = round2(subtotal + taxAmount);
    const totalLow = round2(subtotalLow + Math.max(0, sum('line_total_low', true)) * taxRate);
    const totalHigh = round2(subtotalHigh + Math.max(0, sum('line_total_high', true)) * taxRate);

    const schedule = [{ name: 'Deposit', due_description: 'Due upon acceptance', amount_type: 'percentage', amount_value: deposit }];
    if (deposit < 100) schedule.push({ name: 'Balance', due_description: 'Due upon completion', amount_type: 'percentage', amount_value: 100 - deposit });

    const math = result.lines.map((l, i) =>
      `${l.op === '-' ? '−' : '+'} ${l.label || 'Line ' + (i + 1)}: ${l.parts.map(p => `${p.name} (${p.value})`).join(' × ') || '—'} = ${money(l.amount)}`
    ).join('\n');

    const { data: quoteNumber } = await supabase.rpc('generate_quote_number');
    const { data: quote, error: qErr } = await supabase.from('quotes').insert([{
      quote_number: quoteNumber,
      access_token: require('crypto').randomUUID(),
      customer_id: customerId,
      title: calc.quote_title || form.header_title || form.name || 'Quote',
      status: 'draft',
      quote_type: est ? 'ballpark' : 'final',
      valid_days: validDays,
      expires_at: new Date(Date.now() + validDays * 86400000).toISOString(),
      deposit_type: 'percentage',
      deposit_value: deposit,
      payment_schedule: schedule,
      terms_and_conditions: (terms && terms.value && terms.value.quote) || null,
      internal_notes: `Created automatically from the "${form.name}" booking form calculator for ${customerName || 'the customer'}.\n\n${math}\n\nCalculator total: ${money(result.total)}`,
      tax_rate: taxRate,
      subtotal, subtotal_low: subtotalLow, subtotal_high: subtotalHigh,
      tax_amount: taxAmount,
      total, total_low: totalLow, total_high: totalHigh,
      packages_enabled: false
    }]).select().single();
    if (qErr) throw qErr;

    const { error: liErr } = await supabase.from('quote_line_items').insert(lineRows.map(r => ({ ...r, quote_id: quote.id })));
    if (liErr) throw liErr;

    // Tie the quote to the lead's deal (this is what puts it in the deal's pipeline)
    await supabase.from('jobs').update({ quote_id: quote.id, estimated_value: total, updated_at: new Date().toISOString() }).eq('id', deal.id);

    let emailed = false, emailError = null;
    if (calc.email_quote) {
      try {
        const sendQuote = require('./send-quote-email').handler;
        const res = await sendQuote({ httpMethod: 'POST', headers: {}, body: JSON.stringify({ quoteId: quote.id }) });
        emailed = res.statusCode === 200;
        if (!emailed) emailError = res.body;
      } catch (e) { emailError = e.message; }
      if (emailError) console.error('[form-quote] quote email failed:', emailError);
    }

    return { quote, total, emailed, emailError };
  } catch (err) {
    console.error('[form-quote] could not create quote:', err);
    return { error: err.message || String(err) };
  }
}

module.exports = { createQuoteFromForm };
