-- Migration: start the HCD Books library fresh with two items
--   1. Archives every existing library item and pricing attribute (hidden, NOT deleted).
--   2. Creates library "Homestead Cabinet Design" with folders "Cabinet Renovations" and "New Cabinets", and adds items
--      "Cabinet Renovation" (in its folder) and "New Cabinets" (in its folder) with their attributes and variables.
-- Needs the archive columns (database/migration-archive-library.sql); they are added below if missing.
-- Prices that already exist in HCD Books (the rates the Cabinet Estimator reads) are copied from those rows
-- by id, so nothing is retyped. Safe to re-run: it does nothing if "Cabinet Renovation" is already live.
-- Archived rows stay in the database, so the Cabinet Estimator and Instant Quote keep reading their prices by id.
SET search_path = public, extensions;

ALTER TABLE public.items_catalog ADD COLUMN IF NOT EXISTS is_archived boolean NOT NULL DEFAULT false;
ALTER TABLE public.pricing_attributes ADD COLUMN IF NOT EXISTS is_archived boolean NOT NULL DEFAULT false;
ALTER TABLE public.pricing_attribute_options ADD COLUMN IF NOT EXISTS description text;

-- helpers: read a rate / price type from an existing option by id (0 / 'each' if the row is missing)
CREATE OR REPLACE FUNCTION pg_temp.rate(p uuid) RETURNS numeric LANGUAGE sql AS
$$ SELECT COALESCE((SELECT unit_price FROM public.pricing_attribute_options WHERE id = p), 0) $$;
CREATE OR REPLACE FUNCTION pg_temp.ptype(p uuid) RETURNS text LANGUAGE sql AS
$$ SELECT COALESCE((SELECT pricing_type FROM public.pricing_attribute_options WHERE id = p), 'each') $$;

DO $$
DECLARE
  lib_id uuid; fold_ren uuid; fold_new uuid;
  it_ren uuid; it_new uuid;
  a_wood uuid; a_overlay uuid; a_doors uuid; a_hinges uuid; a_dbox uuid; a_pull uuid; a_trash uuid; a_lazy uuid;
  a_ends uuid; a_backs uuid; a_mold uuid; a_fee uuid; a_boxes uuid; a_inst uuid; a_face uuid;
BEGIN
  IF EXISTS (SELECT 1 FROM public.items_catalog WHERE name = 'Cabinet Renovation' AND NOT is_archived) THEN
    RAISE NOTICE 'Cabinet Renovation already exists; nothing to do.';
    RETURN;
  END IF;

  -- library "Homestead Cabinet Design" and its two folders (reused if they already exist)
  SELECT id INTO lib_id FROM public.libraries WHERE lower(name) = 'homestead cabinet design' LIMIT 1;
  IF lib_id IS NULL THEN
    INSERT INTO public.libraries (name, is_default, sort_order)
      VALUES ('Homestead Cabinet Design', false, (SELECT COALESCE(MAX(sort_order), 0) + 1 FROM public.libraries))
      RETURNING id INTO lib_id;
  END IF;
  SELECT id INTO fold_ren FROM public.library_folders WHERE library_id = lib_id AND parent_id IS NULL AND lower(name) = 'cabinet renovations' LIMIT 1;
  IF fold_ren IS NULL THEN
    INSERT INTO public.library_folders (library_id, name, sort_order) VALUES (lib_id, 'Cabinet Renovations', 1) RETURNING id INTO fold_ren;
  END IF;
  SELECT id INTO fold_new FROM public.library_folders WHERE library_id = lib_id AND parent_id IS NULL AND lower(name) = 'new cabinets' LIMIT 1;
  IF fold_new IS NULL THEN
    INSERT INTO public.library_folders (library_id, name, sort_order) VALUES (lib_id, 'New Cabinets', 2) RETURNING id INTO fold_new;
  END IF;

  -- 1. archive everything that exists now
  UPDATE public.items_catalog SET is_archived = true WHERE NOT is_archived;
  UPDATE public.pricing_attributes SET is_archived = true WHERE NOT is_archived;

  -- 2. items
  INSERT INTO public.items_catalog (name, description, library_id, folder_id, is_active, sort_order)
    VALUES ('Cabinet Renovation', 'Reface or refinish existing cabinets: doors, drawer fronts, hinges, drawers, pullouts, ends, backs and moldings.', lib_id, fold_ren, true, 1)
    RETURNING id INTO it_ren;
  INSERT INTO public.items_catalog (name, description, library_id, folder_id, is_active, sort_order)
    VALUES ('New Cabinets', 'New plywood cabinet boxes with face frames, doors, drawers and installation.', lib_id, fold_new, true, 2)
    RETURNING id INTO it_new;

  -- 3. attributes and their variables
  -- Wood type: the hardwood species and paint grade options, copied from "Materials - Faces, doors, moldings"
  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Wood type', 'Material rate per square foot for doors, drawer fronts, ends, backs and moldings.', true, 1, false) RETURNING id INTO a_wood;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order)
    SELECT a_wood, name, unit_price, 'sqft', is_default, sort_order FROM public.pricing_attribute_options
    WHERE attribute_id = '59fdab9e-1d46-4e02-9b0a-d1ce3259861a'
      AND (name ~* '^hardwood\s*-' OR name ~* '^paint grade') AND unit_price > 0;

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Door overlay', 'Sets the square feet per door and drawer front. Full: wall 4.5, base 3, tall 8.5, drawer front 2. Partial: 3.6, 2.5, 7, 1.7.', true, 2, false) RETURNING id INTO a_overlay;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_overlay, 'Full overlay',    0, 'each', true,  1, 'Doors and drawer fronts cover most of the face frame.'),
    (a_overlay, 'Partial overlay', 0, 'each', false, 2, 'Smaller doors and drawer fronts, more frame showing.');

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Doors & drawer fronts', 'Material = quantity x square feet x wood rate. Installation is per piece (wall, base, tall doors and drawer fronts).', true, 3, false) RETURNING id INTO a_doors;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_doors, 'Wall doors, full overlay',           0, 'each', false, 1, '4.5 sq ft each x wood rate'),
    (a_doors, 'Wall doors, partial overlay',        0, 'each', false, 2, '3.6 sq ft each x wood rate'),
    (a_doors, 'Base doors, full overlay',           0, 'each', false, 3, '3 sq ft each x wood rate'),
    (a_doors, 'Base doors, partial overlay',        0, 'each', false, 4, '2.5 sq ft each x wood rate'),
    (a_doors, 'Tall doors, full overlay',           0, 'each', false, 5, '8.5 sq ft each x wood rate'),
    (a_doors, 'Tall doors, partial overlay',        0, 'each', false, 6, '7 sq ft each x wood rate'),
    (a_doors, 'Drawer fronts, full overlay',        0, 'each', false, 7, '2 sq ft each x wood rate. Includes sink fronts.'),
    (a_doors, 'Drawer fronts, partial overlay',     0, 'each', false, 8, '1.7 sq ft each x wood rate. Includes sink fronts.'),
    (a_doors, 'Installation (per door or drawer front)', pg_temp.rate('a1b97126-f285-47f8-9b5c-29dc951e988b'), 'each', false, 9, 'Charged on every door and drawer front.');

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Hinges', '2 hinges per door (wall, base and tall doors; not drawer fronts).', true, 4, false) RETURNING id INTO a_hinges;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_hinges, 'Full overlay face frame (compact hinge)', pg_temp.rate('e50b1485-63fa-428f-b888-3db1ef8bcb32'), 'each', true,  1, 'Per hinge'),
    (a_hinges, 'Full inset face frame (clip top hinge)',  pg_temp.rate('73e04be5-c6d8-4beb-9e65-850a1e8966ba'), 'each', false, 2, 'Per hinge'),
    (a_hinges, 'Frameless (clip top hinge)',              pg_temp.rate('73e04be5-c6d8-4beb-9e65-850a1e8966ba'), 'each', false, 3, 'Per hinge');

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('New drawer boxes', 'Optional. Each new box also gets a soft-close slide.', true, 5, false) RETURNING id INTO a_dbox;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_dbox, 'Drawer box (installed)', pg_temp.rate('a55ce974-b116-4c4a-bc7a-b26c0609062d'), 'each', false, 1, 'Solid maple, dovetailed, installed.'),
    (a_dbox, 'Soft-close slides',      pg_temp.rate('10d15f8e-72d9-447a-85dd-b7a7c1782994'), 'each', false, 2, 'Per drawer');

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Pullouts', 'Roll-out drawers: 1 or 2 per base cabinet, 5 per pantry.', true, 6, false) RETURNING id INTO a_pull;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order) VALUES
    (a_pull, 'Pullout drawer (installed)', pg_temp.rate('fec2ce7a-dcc7-454e-9b15-dc961f931c02'), 'each', false, 1);

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Trash pullouts', 'Installed.', true, 7, false) RETURNING id INTO a_trash;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_trash, 'Single can', pg_temp.rate('ae49fcaa-0f76-4a19-992f-159dc6eac270'), 'each', false, 1, '12-15" opening'),
    (a_trash, 'Double can', pg_temp.rate('5cdd2d58-150c-4673-8380-07329f02c743'), 'each', false, 2, '15-18" opening');

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Lazy Susans', 'Corner lazy Susans, installed.', true, 8, false) RETURNING id INTO a_lazy;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order) VALUES
    (a_lazy, 'White polymer', pg_temp.rate('e668b8f3-0541-41d2-a3ec-30626d1b8fe7'), 'each', false, 1),
    (a_lazy, 'Wood trays',    pg_temp.rate('33c6a12c-b719-4912-b352-1983891ebcba'), 'each', false, 2);

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('End panels', 'Material = quantity x square feet x wood rate, plus installation per end.', true, 9, false) RETURNING id INTO a_ends;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_ends, 'Upper cabinet end', 0, 'each', false, 1, '3 sq ft each x wood rate'),
    (a_ends, 'Base cabinet end',  0, 'each', false, 2, '6 sq ft each x wood rate'),
    (a_ends, 'Tall cabinet end',  0, 'each', false, 3, '14 sq ft each x wood rate'),
    (a_ends, 'Installation (per end)', pg_temp.rate('fe0d91ed-63d2-4be5-a982-4c25137a19b8'), 'each', false, 4, NULL);

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Island / peninsula backs', 'Square feet = longer end of the length range x 3 ft high, at the wood rate, plus installation.', true, 10, false) RETURNING id INTO a_backs;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_backs, '3-5 ft back',  0, 'each', false, 1, '15 sq ft x wood rate'),
    (a_backs, '5-7 ft back',  0, 'each', false, 2, '21 sq ft x wood rate'),
    (a_backs, '7-8 ft back',  0, 'each', false, 3, '24 sq ft x wood rate'),
    (a_backs, '8-10 ft back', 0, 'each', false, 4, '30 sq ft x wood rate'),
    (a_backs, 'Installation (per back)', pg_temp.rate('3d11a89a-022a-413c-ba63-b61dbb6ee0cd'), 'each', false, 5, NULL);

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Moldings', 'Crown and baseboard, each priced on its longest run, rounded up to: 8, 16, 32, 40, 48, 56 or 64 ft.', true, 11, false) RETURNING id INTO a_mold;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_mold, 'Material', 0, 'linft', false, 1, 'Priced length (ft) x wood rate per sq ft'),
    (a_mold, 'Installation (per 8 ft section)', 250, 'each', false, 2, 'Sections = priced length / 8');

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Design fee', 'Whole-kitchen reface or design fee. Editable per job.', true, 12, false) RETURNING id INTO a_fee;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order) VALUES
    (a_fee, 'Design fee', 500, 'each', true, 1);

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Cabinet boxes (plywood only)', 'Per linear inch. Excludes face frames, doors, drawers and ends. The Cabinet Estimator charges 75% of these rates.', true, 13, false) RETURNING id INTO a_boxes;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description) VALUES
    (a_boxes, 'Base cabinets',      pg_temp.rate('0664848c-3a67-4419-b133-0a735b211e15'), pg_temp.ptype('0664848c-3a67-4419-b133-0a735b211e15'), false, 1, 'Per linear inch'),
    (a_boxes, '30" upper cabinets', pg_temp.rate('04ba79cd-18d0-42b9-bcd7-b97b256b3d28'), pg_temp.ptype('04ba79cd-18d0-42b9-bcd7-b97b256b3d28'), false, 2, 'Per linear inch'),
    (a_boxes, '36" upper cabinets', pg_temp.rate('8d647e2c-39bb-44f6-94f0-934b45c58d63'), pg_temp.ptype('8d647e2c-39bb-44f6-94f0-934b45c58d63'), false, 3, 'Per linear inch'),
    (a_boxes, '42" upper cabinets', pg_temp.rate('405e6623-c774-497b-aab3-b5758c2d73c6'), pg_temp.ptype('405e6623-c774-497b-aab3-b5758c2d73c6'), false, 4, 'Per linear inch'),
    (a_boxes, 'Tall cabinets',      pg_temp.rate('947fe5e1-d285-400e-b2a2-22645ac1b389'), pg_temp.ptype('947fe5e1-d285-400e-b2a2-22645ac1b389'), false, 5, 'Per linear inch');

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('New cabinet installation', 'Optional. Boxes only: box inches / 12 x rate per linear foot.', true, 14, false) RETURNING id INTO a_inst;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order) VALUES
    (a_inst, 'Base cabinets',             150, 'linft', false, 1),
    (a_inst, 'Upper cabinets (30, 36, 42)', 100, 'linft', false, 2),
    (a_inst, 'Tall cabinets',             200, 'linft', false, 3);

  INSERT INTO public.pricing_attributes (name, description, is_active, sort_order, is_public)
    VALUES ('Face frames', 'New cabinets only: 3 sq ft per door or drawer front opening, priced as face frame material.', true, 15, false) RETURNING id INTO a_face;
  INSERT INTO public.pricing_attribute_options (attribute_id, name, unit_price, pricing_type, is_default, sort_order, description)
    SELECT a_face, name, unit_price, 'sqft', true, 1, 'Per sq ft. 3 sq ft per opening.' FROM public.pricing_attribute_options
    WHERE attribute_id = '9ca836c6-c367-448b-a365-4b3bb4ccc56b' AND is_default LIMIT 1;

  -- 4. attach attributes to the items
  INSERT INTO public.catalog_item_attributes (item_id, attribute_id, is_required, sort_order, pricing_type) VALUES
    (it_ren, a_wood,    true,  1, 'sqft'),
    (it_ren, a_overlay, true,  2, 'each'),
    (it_ren, a_doors,   true,  3, 'each'),
    (it_ren, a_hinges,  true,  4, 'each'),
    (it_ren, a_dbox,    false, 5, 'each'),
    (it_ren, a_pull,    false, 6, 'each'),
    (it_ren, a_trash,   false, 7, 'each'),
    (it_ren, a_lazy,    false, 8, 'each'),
    (it_ren, a_ends,    false, 9, 'each'),
    (it_ren, a_backs,   false, 10, 'each'),
    (it_ren, a_mold,    false, 11, 'linft'),
    (it_ren, a_fee,     false, 12, 'each'),
    (it_new, a_wood,    true,  1, 'sqft'),
    (it_new, a_boxes,   true,  2, 'linft'),
    (it_new, a_inst,    false, 3, 'linft'),
    (it_new, a_face,    true,  4, 'sqft'),
    (it_new, a_overlay, true,  5, 'each'),
    (it_new, a_doors,   true,  6, 'each'),
    (it_new, a_hinges,  true,  7, 'each'),
    (it_new, a_dbox,    false, 8, 'each'),
    (it_new, a_ends,    false, 9, 'each'),
    (it_new, a_backs,   false, 10, 'each'),
    (it_new, a_mold,    false, 11, 'linft');
END $$;
