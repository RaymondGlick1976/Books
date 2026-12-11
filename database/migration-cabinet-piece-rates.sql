-- Fix: door / end panel / island back / molding variables came through at $0 because their price is
-- (sq ft per piece x wood rate). The quote builder prices each line as $/unit x qty, so store the finished
-- per-piece price at the DEFAULT wood rate. Updates every live copy (Cabinet Renovation + Cabinet Options items).
-- Re-run any time the wood rate changes. Returns the wood rate used and the number of rows updated.
WITH wood AS (
  SELECT COALESCE(
    (SELECT o.unit_price FROM pricing_attribute_options o JOIN pricing_attributes a ON a.id = o.attribute_id
      WHERE a.name = 'Wood type' AND NOT a.is_archived AND o.is_default AND o.unit_price > 0
      ORDER BY a.created_at, o.sort_order LIMIT 1),
    (SELECT MIN(o.unit_price) FROM pricing_attribute_options o JOIN pricing_attributes a ON a.id = o.attribute_id
      WHERE a.name = 'Wood type' AND NOT a.is_archived AND o.unit_price > 0)
  ) AS rate
),
sizes(attr, opt, sqft, ptype) AS (VALUES
  ('Doors & drawer fronts', 'Wall doors, full overlay',       4.5, 'each'),
  ('Doors & drawer fronts', 'Wall doors, partial overlay',    3.6, 'each'),
  ('Doors & drawer fronts', 'Base doors, full overlay',       3,   'each'),
  ('Doors & drawer fronts', 'Base doors, partial overlay',    2.5, 'each'),
  ('Doors & drawer fronts', 'Tall doors, full overlay',       8.5, 'each'),
  ('Doors & drawer fronts', 'Tall doors, partial overlay',    7,   'each'),
  ('Doors & drawer fronts', 'Drawer fronts, full overlay',    2,   'each'),
  ('Doors & drawer fronts', 'Drawer fronts, partial overlay', 1.7, 'each'),
  ('End panels', 'Upper cabinet end', 3,  'each'),
  ('End panels', 'Base cabinet end',  6,  'each'),
  ('End panels', 'Tall cabinet end',  14, 'each'),
  ('Island / peninsula backs', '3-5 ft back',  15, 'each'),
  ('Island / peninsula backs', '5-7 ft back',  21, 'each'),
  ('Island / peninsula backs', '7-8 ft back',  24, 'each'),
  ('Island / peninsula backs', '8-10 ft back', 30, 'each'),
  ('Moldings', 'Material', 1, 'linft')
),
upd AS (
  UPDATE pricing_attribute_options o
  SET unit_price = ROUND(s.sqft * w.rate, 2), pricing_type = s.ptype
  FROM pricing_attributes a, sizes s, wood w
  WHERE a.id = o.attribute_id AND NOT a.is_archived AND a.name = s.attr AND o.name = s.opt
  RETURNING 1
)
SELECT (SELECT rate FROM wood) AS wood_rate_used, (SELECT COUNT(*) FROM upd) AS rows_updated;
