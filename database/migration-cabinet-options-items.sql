-- Migration: optional "Cabinet Options" library items (each a stand-alone copy of a Cabinet Renovation piece,
-- so it can be quoted as an optional line item). Each item gets its OWN copy of the attributes and variables
-- that Cabinet Renovation uses (values copied now, edited independently afterwards). Anything made of wood
-- also gets its own Wood type attribute. Needs migration-fresh-cabinet-library.sql applied first.
-- Safe to re-run: items that already exist in the folder are skipped.
SET search_path = public, extensions;

DO $$
DECLARE
  lib uuid; fold uuid; ren uuid; rec record; it uuid; src record; new_attr uuid;
BEGIN
  SELECT id INTO lib FROM libraries WHERE lower(name) = 'homestead cabinet design' LIMIT 1;
  SELECT id INTO ren FROM items_catalog WHERE name = 'Cabinet Renovation' AND NOT is_archived ORDER BY created_at DESC LIMIT 1;
  IF lib IS NULL OR ren IS NULL THEN RAISE EXCEPTION 'Run migration-fresh-cabinet-library.sql first (library or Cabinet Renovation missing).'; END IF;

  SELECT id INTO fold FROM library_folders WHERE library_id = lib AND parent_id IS NULL AND lower(name) = 'cabinet options' LIMIT 1;
  IF fold IS NULL THEN
    INSERT INTO library_folders (library_id, name, sort_order) VALUES (lib, 'Cabinet Options', 3) RETURNING id INTO fold;
  END IF;

  FOR rec IN
    SELECT * FROM (VALUES
      (1, 'Doors / Drawer Fronts', 'Optional: doors and drawer fronts, material and installation.',      ARRAY['Wood type','Door overlay','Doors & drawer fronts']),
      (2, 'Hinges',                'Optional: hinges, 2 per door.',                                      ARRAY['Hinges']),
      (3, 'Drawer Boxes',          'Optional: new drawer boxes with soft-close slides.',                 ARRAY['New drawer boxes']),
      (4, 'Pullouts',              'Optional: roll-out drawers.',                                        ARRAY['Pullouts']),
      (5, 'Trash Pullouts',        'Optional: single or double trash pullouts.',                         ARRAY['Trash pullouts']),
      (6, 'Lazy Susans',           'Optional: corner lazy Susans.',                                      ARRAY['Lazy Susans']),
      (7, 'Island Backs',          'Optional: island / peninsula backs, material and installation.',     ARRAY['Wood type','Island / peninsula backs']),
      (8, 'Moldings',              'Optional: crown and baseboard moldings, material and installation.', ARRAY['Wood type','Moldings']),
      (9, 'End Panels',            'Optional: cabinet end panels, material and installation.',           ARRAY['Wood type','End panels'])
    ) AS t(n, nm, descr, attrs)
  LOOP
    IF EXISTS (SELECT 1 FROM items_catalog WHERE folder_id = fold AND name = rec.nm AND NOT is_archived) THEN CONTINUE; END IF;

    INSERT INTO items_catalog (name, description, library_id, folder_id, is_active, sort_order)
      VALUES (rec.nm, rec.descr, lib, fold, true, rec.n) RETURNING id INTO it;

    -- give this item its own copy of each attribute (and its variables) that Cabinet Renovation uses
    FOR src IN
      SELECT pa.*, cia.is_required AS c_req, cia.sort_order AS c_sort, cia.pricing_type AS c_ptype
      FROM catalog_item_attributes cia JOIN pricing_attributes pa ON pa.id = cia.attribute_id
      WHERE cia.item_id = ren AND pa.name = ANY (rec.attrs)
      ORDER BY cia.sort_order
    LOOP
      INSERT INTO pricing_attributes (name, description, is_active, sort_order, is_public, counts_as_base_price, default_markup_percentage)
        VALUES (src.name, src.description, true, src.sort_order, src.is_public, src.counts_as_base_price, src.default_markup_percentage)
        RETURNING id INTO new_attr;
      INSERT INTO pricing_attribute_options (attribute_id, name, description, flat_adjustment, multiplier, is_default, sort_order, pricing_type, unit_price)
        SELECT new_attr, name, description, flat_adjustment, multiplier, is_default, sort_order, pricing_type, unit_price
        FROM pricing_attribute_options WHERE attribute_id = src.id;
      INSERT INTO catalog_item_attributes (item_id, attribute_id, is_required, sort_order, pricing_type)
        VALUES (it, new_attr, src.c_req, src.c_sort, src.c_ptype);
    END LOOP;
  END LOOP;
END $$;
