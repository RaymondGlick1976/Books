-- Wood type is a rate reference ($ per sq ft), not a measured line. Its variables become a "Rate only" price type:
-- the quote shows just the $/sq ft (editable), adds $0 itself, and drives the lines that follow the wood.
-- Run migration-wood-linked-pieces.sql first. Safe to re-run.
SET search_path = public, extensions;

INSERT INTO pricing_types (code, name, label, is_builtin, sort_order)
SELECT 'rate', 'Rate only', 'rate', false, 50
WHERE NOT EXISTS (SELECT 1 FROM pricing_types WHERE code = 'rate');

WITH w AS (SELECT id FROM pricing_attributes WHERE name = 'Wood type' AND NOT is_archived),
o AS (UPDATE pricing_attribute_options SET pricing_type = 'rate' WHERE attribute_id IN (SELECT id FROM w) RETURNING 1),
c AS (UPDATE catalog_item_attributes SET pricing_type = 'each' WHERE attribute_id IN (SELECT id FROM w) RETURNING 1)
SELECT (SELECT COUNT(*) FROM o) AS wood_variables_updated, (SELECT COUNT(*) FROM c) AS item_links_updated;
