-- Variables can follow the Wood type chosen on the same item.
-- sqft_per_piece = square feet per piece. On a quote, price = sqft_per_piece x (selected Wood type rate).
-- NULL = normal fixed price. For moldings, "Material" is 1 (the wood rate per linear foot).
-- Run this BEFORE the app update goes live (the variable editor writes this column). Safe to re-run.
SET search_path = public, extensions;

ALTER TABLE public.pricing_attribute_options ADD COLUMN IF NOT EXISTS sqft_per_piece numeric(10,2);

WITH sizes(attr, opt, sqft) AS (VALUES
  ('Doors & drawer fronts', 'Wall doors, full overlay',       4.5),
  ('Doors & drawer fronts', 'Wall doors, partial overlay',    3.6),
  ('Doors & drawer fronts', 'Base doors, full overlay',       3),
  ('Doors & drawer fronts', 'Base doors, partial overlay',    2.5),
  ('Doors & drawer fronts', 'Tall doors, full overlay',       8.5),
  ('Doors & drawer fronts', 'Tall doors, partial overlay',    7),
  ('Doors & drawer fronts', 'Drawer fronts, full overlay',    2),
  ('Doors & drawer fronts', 'Drawer fronts, partial overlay', 1.7),
  ('End panels', 'Upper cabinet end', 3),
  ('End panels', 'Base cabinet end',  6),
  ('End panels', 'Tall cabinet end',  14),
  ('Island / peninsula backs', '3-5 ft back',  15),
  ('Island / peninsula backs', '5-7 ft back',  21),
  ('Island / peninsula backs', '7-8 ft back',  24),
  ('Island / peninsula backs', '8-10 ft back', 30),
  ('Moldings', 'Material', 1)
), upd AS (
  UPDATE pricing_attribute_options o SET sqft_per_piece = s.sqft
  FROM pricing_attributes a, sizes s
  WHERE a.id = o.attribute_id AND NOT a.is_archived AND a.name = s.attr AND o.name = s.opt
  RETURNING 1
)
SELECT COUNT(*) AS variables_now_following_wood FROM upd;
