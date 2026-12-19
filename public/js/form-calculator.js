// Internal price calculator for booking forms.
// Staff-only: values and totals are never sent to the public form.
//
// booking_form_questions.choice_values (JSONB)
//   dropdown / radio : { "<choice text>": number, ... }
//   checkbox         : { "checked": number }   (value added when ticked; default 1)
//   text / textarea  : not used — the typed answer is read as a number
//
// booking_forms.calculator (JSONB)
//   { lines: [ { label, op: '+'|'-', item_id?, factors: [ { source: '<question id>'|'number', value? } ] } ],
//     create_quote, email_quote, quote_title,
//     single_line: { enabled, question: '<question id>',
//                    variants: { '<answer>': { title, details } }, fallback: { title, details } },
//     estimate: { enabled, range } }
//   item_id = Library item (items_catalog) the line becomes on the auto-created quote
//   Total = sum of lines. Each line combines its fields with the operator set on each field after
//   the first (factor.op: '*' multiply (default), '+' add, '-' subtract, '/' divide), with normal
//   math order: × and ÷ before + and −. E.g. doors × 200 + paint price.
//   single_line.enabled = the quote gets ONE line at the total instead of one line per formula
//   line. Its wording is picked by the customer's answer to single_line.question. In the
//   wording, {Q2} is the answer to question 2 (in form order) and {Q2:short} is the last word
//   of that answer in lower case (e.g. "Stained or Natural Oak" -> "oak").
//   estimate.enabled = the quote is sent as an estimate: price shown as total ± range, and the
//   customer requests an in-home consultation instead of accepting and paying.

(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.FormCalculator = factory();
})(typeof window !== 'undefined' ? window : this, function () {
  function parseNumber(v) {
    if (v === null || v === undefined || v === '') return 0;
    if (typeof v === 'number') return isFinite(v) ? v : 0;
    const n = parseFloat(String(v).replace(/[^0-9.\-]/g, ''));
    return isFinite(n) ? n : 0;
  }

  // Numeric value of one question for a given answer
  function questionValue(q, answer) {
    if (!q) return 0;
    const vals = q.choice_values || {};
    if (q.field_type === 'dropdown' || q.field_type === 'radio') {
      if (answer === null || answer === undefined || answer === '') return 0;
      return parseNumber(vals[answer]);
    }
    if (q.field_type === 'checkbox') {
      const on = answer === true || answer === 'true' || answer === 'on';
      if (!on) return 0;
      return vals.checked === undefined || vals.checked === null || vals.checked === '' ? 1 : parseNumber(vals.checked);
    }
    return parseNumber(answer);
  }

  function opOf(f) { const o = f && f.op; return o === '+' || o === '-' || o === '/' ? o : '*'; }

  // Combine values with their operators: × and ÷ first, then + and −. Dividing by 0 gives 0.
  function combine(parts) {
    if (!parts.length) return 0;
    let total = 0, term = parts[0].value, sign = 1;
    for (let i = 1; i < parts.length; i++) {
      const p = parts[i];
      if (p.op === '*') term *= p.value;
      else if (p.op === '/') term = p.value ? term / p.value : 0;
      else { total += sign * term; sign = p.op === '-' ? -1 : 1; term = p.value; }
    }
    return total + sign * term;
  }

  const OP_SYMBOL = { '*': '×', '/': '÷', '+': '+', '-': '−' };
  // "doors (35) × 200 + Paint (1500)" style text for a line's parts
  function formulaText(parts, fmt) {
    return parts.map((p, i) => (i ? ' ' + OP_SYMBOL[p.op || '*'] + ' ' : '') + fmt(p)).join('');
  }

  // Returns { total, lines: [{ label, op, parts: [{ name, value, missing, op }], amount }] }
  function evaluate(calculator, questions, answers) {
    const qMap = {};
    (questions || []).forEach(q => { qMap[q.id] = q; });
    answers = answers || {};
    const out = { total: 0, lines: [] };
    ((calculator && calculator.lines) || []).forEach(line => {
      const factors = line.factors || [];
      const parts = factors.map(f => {
        if (f.source === 'number') return { name: String(parseNumber(f.value)), value: parseNumber(f.value), missing: false };
        const q = qMap[f.source];
        if (!q) return { name: '(deleted question)', value: 0, missing: true };
        return { name: q.prompt, value: questionValue(q, answers[q.id]), missing: false };
      });
      parts.forEach((p, i) => { p.op = i === 0 ? null : opOf(factors[i]); });
      const amount = combine(parts);
      const sign = line.op === '-' ? -1 : 1;
      out.total += sign * amount;
      out.lines.push({ label: line.label || '', item_id: line.item_id || null, op: line.op === '-' ? '-' : '+', parts, amount });
    });
    out.total = Math.round(out.total * 100) / 100;
    return out;
  }

  function hasFormula(calculator) {
    return !!(calculator && Array.isArray(calculator.lines) && calculator.lines.some(l => (l.factors || []).length));
  }

  function answerText(q, answer) {
    if (!q || answer === null || answer === undefined) return '';
    if (q.field_type === 'checkbox') return (answer === true || answer === 'true' || answer === 'on') ? 'Yes' : 'No';
    return String(answer).trim();
  }

  // Fill {Q1} / {Q1:short} with the customer's answers. questions must be in form order.
  function fillTemplate(text, questions, answers) {
    answers = answers || {};
    return String(text || '').replace(/\{\s*Q(\d+)\s*(?::\s*short\s*)?\}/gi, (m, n) => {
      const q = (questions || [])[parseInt(n, 10) - 1];
      const a = answerText(q, q ? answers[q.id] : '');
      if (!/:\s*short/i.test(m)) return a;
      const words = a.split(/\s+/).filter(Boolean);
      return words.length ? words[words.length - 1].toLowerCase() : '';
    }).replace(/[ \t]{2,}/g, ' ').trim();
  }

  // The single quote line's wording for these answers, or null when single_line is off.
  function singleLineText(calculator, questions, answers) {
    const sl = calculator && calculator.single_line;
    if (!sl || !sl.enabled) return null;
    answers = answers || {};
    const picked = sl.question ? answers[sl.question] : undefined;
    const v = (picked !== undefined && sl.variants && sl.variants[picked]) || {};
    const fb = sl.fallback || {};
    const title = fillTemplate(v.title || fb.title || '', questions, answers);
    const details = fillTemplate(v.details || fb.details || '', questions, answers);
    return { title: title.charAt(0).toUpperCase() + title.slice(1), details };
  }

  // Default email for estimates (calculator.estimate.email_subject / email_body override it).
  // Same {{variables}} as the quote email template.
  const ESTIMATE_EMAIL_SUBJECT = 'Your estimate: {{quote_title}}';
  const ESTIMATE_EMAIL_BODY = [
    'Hi {{first_name}},',
    'Thanks for using our online quote! Based on your answers, your estimate is {{total}}.',
    "This is an estimate, not a final price. Every kitchen is a little different, so the next step is a free in-home consultation. We'll look at your cabinets, go over colors and details, and then send your final quote.",
    'Click "View Estimate" below to see the details, then click "Request My In-Home Consultation" and we\'ll reach out to set up a time. There\'s nothing to pay today.',
    'Questions? Just reply to this email.',
    'Thanks,\n{{company_name}}'
  ].join('\n\n');

  return { parseNumber, questionValue, evaluate, hasFormula, formulaText, fillTemplate, singleLineText, ESTIMATE_EMAIL_SUBJECT, ESTIMATE_EMAIL_BODY };
});
