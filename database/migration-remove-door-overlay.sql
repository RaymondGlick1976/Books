-- Door overlay was redundant: the door and drawer front variables are already split into full / partial overlay.
-- Archive it (hidden, not deleted) so it stops showing on Cabinet Renovation, New Cabinets and Doors / Drawer Fronts.
-- Quotes that already use it keep their saved lines.
UPDATE pricing_attributes SET is_archived = true
WHERE name = 'Door overlay' AND NOT is_archived
RETURNING id, name;
