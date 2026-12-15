-- =============================================
-- ONE CALENDAR PER PIPELINE
-- Each pipeline has its own calendar: an appointment belongs to one pipeline (appointments.pipeline_id),
-- and the Pipeline page shows only the current pipeline's appointments. Switching the pipeline
-- switches the calendar with it. Safe to run more than once.
--
-- What it does (and nothing else):
--   1. Adds appointments.pipeline_id.
--   2. Existing appointments linked to a deal go on that deal's pipeline calendar;
--      every other existing appointment goes on the default pipeline's calendar.
--   3. A new appointment saved without a calendar (online booking, imports) gets one the same way.
-- No appointment is deleted or otherwise changed.
-- =============================================

ALTER TABLE appointments ADD COLUMN IF NOT EXISTS pipeline_id UUID REFERENCES pipelines(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_appointments_pipeline ON appointments(pipeline_id);

UPDATE appointments a SET pipeline_id = s.pipeline_id
FROM jobs j JOIN job_stages s ON s.stage_id = j.stage
WHERE a.pipeline_id IS NULL AND a.deal_id = j.id AND s.pipeline_id IS NOT NULL;

UPDATE appointments SET pipeline_id = (SELECT id FROM pipelines ORDER BY is_default DESC NULLS LAST, sort_order, created_at LIMIT 1)
WHERE pipeline_id IS NULL;

CREATE OR REPLACE FUNCTION public.fill_appointment_pipeline()
RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF NEW.pipeline_id IS NULL AND NEW.deal_id IS NOT NULL THEN
    SELECT s.pipeline_id INTO NEW.pipeline_id
    FROM jobs j JOIN job_stages s ON s.stage_id = j.stage
    WHERE j.id = NEW.deal_id LIMIT 1;
  END IF;
  IF NEW.pipeline_id IS NULL THEN
    SELECT id INTO NEW.pipeline_id FROM pipelines
    ORDER BY is_default DESC NULLS LAST, sort_order, created_at LIMIT 1;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS fill_appointment_pipeline ON appointments;
CREATE TRIGGER fill_appointment_pipeline BEFORE INSERT ON appointments
  FOR EACH ROW EXECUTE FUNCTION public.fill_appointment_pipeline();

-- Check: appointments on each calendar
SELECT p.name AS calendar, count(a.id) AS appointments
FROM pipelines p LEFT JOIN appointments a ON a.pipeline_id = p.id
GROUP BY p.name, p.sort_order ORDER BY p.sort_order;
