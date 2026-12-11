-- READ-ONLY preview: counts what migration-fresh-cabinet-library.sql will touch. Changes nothing.
-- (Works before or after the archive columns exist.)
SELECT 'library items that will be archived' AS what, COUNT(*) AS rows FROM public.items_catalog
UNION ALL
SELECT 'pricing attributes that will be archived', COUNT(*) FROM public.pricing_attributes
UNION ALL
SELECT 'variables (options) under those attributes, kept as-is', COUNT(*) FROM public.pricing_attribute_options
UNION ALL
SELECT 'libraries named Homestead Cabinet Design already', COUNT(*) FROM public.libraries WHERE lower(name) = 'homestead cabinet design'
UNION ALL
SELECT 'rates the new items copy that exist (of 17 ids)', COUNT(*) FROM public.pricing_attribute_options WHERE id IN (
 'a1b97126-f285-47f8-9b5c-29dc951e988b','e50b1485-63fa-428f-b888-3db1ef8bcb32','73e04be5-c6d8-4beb-9e65-850a1e8966ba',
 'a55ce974-b116-4c4a-bc7a-b26c0609062d','10d15f8e-72d9-447a-85dd-b7a7c1782994','fec2ce7a-dcc7-454e-9b15-dc961f931c02',
 'ae49fcaa-0f76-4a19-992f-159dc6eac270','5cdd2d58-150c-4673-8380-07329f02c743','e668b8f3-0541-41d2-a3ec-30626d1b8fe7',
 '33c6a12c-b719-4912-b352-1983891ebcba','fe0d91ed-63d2-4be5-a982-4c25137a19b8','3d11a89a-022a-413c-ba63-b61dbb6ee0cd',
 '0664848c-3a67-4419-b133-0a735b211e15','04ba79cd-18d0-42b9-bcd7-b97b256b3d28','8d647e2c-39bb-44f6-94f0-934b45c58d63',
 '405e6623-c774-497b-aab3-b5758c2d73c6','947fe5e1-d285-400e-b2a2-22645ac1b389')
UNION ALL
SELECT 'wood-type options that will be copied', COUNT(*) FROM public.pricing_attribute_options
 WHERE attribute_id = '59fdab9e-1d46-4e02-9b0a-d1ce3259861a' AND (name ~* '^hardwood\s*-' OR name ~* '^paint grade') AND unit_price > 0;
