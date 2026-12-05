BEGIN;

ALTER TABLE public.scans
  ADD COLUMN IF NOT EXISTS malignant_probability real
    CHECK (malignant_probability IS NULL OR malignant_probability BETWEEN 0 AND 1),
  ADD COLUMN IF NOT EXISTS top_class text,
  ADD COLUMN IF NOT EXISTS class_probabilities jsonb
    CHECK (class_probabilities IS NULL OR jsonb_typeof(class_probabilities) = 'object'),
  ADD COLUMN IF NOT EXISTS model_version text;

ALTER TABLE public.scans DROP CONSTRAINT IF EXISTS scans_diagnosis_check;
ALTER TABLE public.scans ADD CONSTRAINT scans_diagnosis_check CHECK (
  diagnosis IS NULL OR diagnosis IN ('cancer_detected', 'not_detected', 'melanoma', 'non_melanoma')
) NOT VALID;

ALTER TABLE public.scans DROP CONSTRAINT IF EXISTS scans_device_uid_fkey;
DROP TABLE IF EXISTS public.devices;

ALTER TABLE public.scans
  DROP COLUMN IF EXISTS asymmetry,
  DROP COLUMN IF EXISTS border,
  DROP COLUMN IF EXISTS color,
  DROP COLUMN IF EXISTS diameter,
  DROP COLUMN IF EXISTS stage,
  DROP COLUMN IF EXISTS recommendation,
  DROP COLUMN IF EXISTS confidence,
  DROP COLUMN IF EXISTS device_uid;

ALTER TABLE public.scans ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "scans_insert_own" ON public.scans;
CREATE POLICY "scans_insert_own" ON public.scans
  FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));
GRANT INSERT ON public.scans TO authenticated;

DROP POLICY IF EXISTS "scan_images_insert_own" ON storage.objects;
CREATE POLICY "scan_images_insert_own" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'scan-images'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
  );
DROP POLICY IF EXISTS "scan_images_delete_own" ON storage.objects;
CREATE POLICY "scan_images_delete_own" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'scan-images'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
  );

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_proc p ON p.oid = t.tgfoid
    WHERE t.tgrelid = 'auth.users'::regclass
      AND NOT t.tgisinternal
      AND p.prosrc ~ '(device_token|is_currently_connected|device_last_seen_at)'
  ) THEN
    RAISE NOTICE 'Trigger signup masih merujuk kolom perangkat; kolom profiles tidak dihapus.';
  ELSE
    ALTER TABLE public.profiles
      DROP COLUMN IF EXISTS device_token,
      DROP COLUMN IF EXISTS is_currently_connected,
      DROP COLUMN IF EXISTS device_last_seen_at;
  END IF;
END
$$;

COMMIT;
