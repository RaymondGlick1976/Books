-- Installation gets its own attribute for each thing that needs it, with the quantity filled in automatically
-- from the lines it installs (doors + drawer fronts, end panels, island backs, molding sections of 8 ft).
-- The existing installation variables (and their rates) are moved, not recreated. Already applied to HCD Books.
ALTER TABLE public.pricing_attribute_options ADD COLUMN IF NOT EXISTS qty_source_attr text;  -- attribute whose line quantities are counted
ALTER TABLE public.pricing_attribute_options ADD COLUMN IF NOT EXISTS qty_divisor numeric(10,2); -- count / divisor, rounded up

DO $$
DECLARE r record; new_attr uuid;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('Doors & drawer fronts',   'Door & drawer front installation', 'ca25153b-c86a-46e5-a121-9e97e90a8657'::uuid, 1, 'Quantity fills in from the doors and drawer fronts on this item.'),
    ('End panels',              'End panel installation',           '6e6261d6-1679-4ce7-81bf-970ebdb78124'::uuid, 1, 'Quantity fills in from the end panels on this item.'),
    ('Island / peninsula backs','Island back installation',         'dad3b5cb-e222-421c-9df8-351a0ff873d3'::uuid, 1, 'Quantity fills in from the island / peninsula backs on this item.'),
    ('Moldings',                'Molding installation',             'fb7431ce-05e7-48e0-a8cf-c2fd06bcb0d5'::uuid, 8, 'Sections of 8 ft, figured from the molding lin. ft. on this item.')
  ) AS t(src, newname, opt_id, divisor, descr)
  LOOP
    IF EXISTS (SELECT 1 FROM pricing_attributes WHERE name = r.newname AND NOT is_archived) THEN CONTINUE; END IF;
    INSERT INTO pricing_attributes (name, description, is_active, sort_order, is_public)
      VALUES (r.newname, r.descr, true, 50, false) RETURNING id INTO new_attr;
    UPDATE pricing_attribute_options
      SET attribute_id = new_attr, qty_source_attr = r.src, qty_divisor = r.divisor, sort_order = 1, is_default = true
      WHERE id = r.opt_id;
    INSERT INTO catalog_item_attributes (item_id, attribute_id, is_required, sort_order, pricing_type)
      SELECT cia.item_id, new_attr, false, 50, 'each'
      FROM catalog_item_attributes cia
      JOIN pricing_attributes sa ON sa.id = cia.attribute_id AND sa.name = r.src AND NOT sa.is_archived
      JOIN items_catalog i ON i.id = cia.item_id AND NOT i.is_archived;
  END LOOP;
END $$;
