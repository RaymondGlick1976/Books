-- =============================================
-- TWO DEAL PIPELINES + STAGE AUTOMATION KEYS
-- Run in the HCD Books Supabase SQL editor. Safe to run more than once.
--
-- What it does (and nothing else):
--   1. Creates the `pipelines` table with two pipelines:
--        "Homestead Cabinet Design" (default)  and  "CY Interiors"
--   2. Adds job_stages.pipeline_id and job_stages.automation_key
--   3. Puts ALL existing stages (and so all existing deals) in "Homestead Cabinet Design".
--      No stage is deleted, renamed, reordered or recoloured, and no deal is moved.
--   4. Gives "CY Interiors" its own copy of those stages. Copies get the stage id
--      "ci-<original id>" (stage ids must be unique); label, color and order are copied.
--   5. automation_key = the original stage's id, in BOTH pipelines. Automations (quote sent,
--      quote accepted, appointment booked, quote expired) find a stage by this key inside the
--      deal's own pipeline, so renaming a stage never breaks them.
-- =============================================

CREATE TABLE IF NOT EXISTS pipelines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name VARCHAR(100) NOT NULL,
  sort_order INTEGER DEFAULT 0,
  is_default BOOLEAN DEFAULT false,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE job_stages ADD COLUMN IF NOT EXISTS pipeline_id UUID REFERENCES pipelines(id) ON DELETE CASCADE;
ALTER TABLE job_stages ADD COLUMN IF NOT EXISTS automation_key VARCHAR(50);
CREATE INDEX IF NOT EXISTS idx_job_stages_pipeline ON job_stages(pipeline_id);

-- Same access as job_stages: staff-only if the staff-only policy is in place, otherwise the same open policy
ALTER TABLE pipelines ENABLE ROW LEVEL SECURITY;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'job_stages' AND policyname = 'staff_full_access')
     AND EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'is_staff') THEN
    DROP POLICY IF EXISTS staff_full_access ON pipelines;
    CREATE POLICY staff_full_access ON pipelines FOR ALL TO authenticated USING (public.is_staff()) WITH CHECK (public.is_staff());
  ELSE
    DROP POLICY IF EXISTS "Allow all access to pipelines" ON pipelines;
    CREATE POLICY "Allow all access to pipelines" ON pipelines FOR ALL USING (true) WITH CHECK (true);
  END IF;
END $$;

-- The two pipelines
INSERT INTO pipelines (name, sort_order, is_default)
SELECT 'Homestead Cabinet Design', 0, true
WHERE NOT EXISTS (SELECT 1 FROM pipelines WHERE is_default);

INSERT INTO pipelines (name, sort_order, is_default)
SELECT 'CY Interiors', 1, false
WHERE NOT EXISTS (SELECT 1 FROM pipelines WHERE name = 'CY Interiors');

-- Every existing stage (and so every existing deal) goes in the default pipeline
UPDATE job_stages
SET pipeline_id = (SELECT id FROM pipelines WHERE is_default LIMIT 1)
WHERE pipeline_id IS NULL;

UPDATE job_stages SET automation_key = stage_id WHERE automation_key IS NULL;

-- "CY Interiors" gets its own copy of the stages
INSERT INTO job_stages (stage_id, label, color, sort_order, is_active, pipeline_id, automation_key)
SELECT 'ci-' || s.stage_id, s.label, s.color, s.sort_order, s.is_active,
       (SELECT id FROM pipelines WHERE name = 'CY Interiors' LIMIT 1), s.automation_key
FROM job_stages s
WHERE s.pipeline_id = (SELECT id FROM pipelines WHERE is_default LIMIT 1)
  AND NOT EXISTS (SELECT 1 FROM job_stages c WHERE c.stage_id = 'ci-' || s.stage_id);

-- Check: stages per pipeline (the two counts should match) and how many deals sit in each
SELECT p.name, count(DISTINCT s.id) AS stages, count(j.id) AS deals
FROM pipelines p
LEFT JOIN job_stages s ON s.pipeline_id = p.id
LEFT JOIN jobs j ON j.stage = s.stage_id
GROUP BY p.name, p.sort_order ORDER BY p.sort_order;
