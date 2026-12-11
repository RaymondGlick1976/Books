-- Pricing rules on a variable (optional). Stored as JSON, applied by the quote builder:
--   percent_of: [attribute names]   -> price % is taken on those lines' totals (use with price type Percentage)
--   min_charge: number              -> a line above $0 but below this is charged this
--   tiers: [{upto, price}]          -> unit price by quantity (or sq ft): first tier whose upto covers it
--   only_with: [attribute names]    -> line is $0 unless one of those attributes is on the item
--   waive_over: number              -> line is $0 when the other lines on the item add up to more than this
-- (Quantity follows other lines uses qty_source_attr / qty_divisor; wood-following price uses sqft_per_piece.)
-- Already applied to HCD Books.
ALTER TABLE public.pricing_attribute_options ADD COLUMN IF NOT EXISTS rules jsonb;
