-- =====================================================================
-- SkinSense: database setup for a NEW Supabase project
-- Run once in Supabase Dashboard > SQL Editor.
--
-- Do NOT create auth.* or storage.* tables: every Supabase project already
-- has them. This script only adds the SkinSense parts on top.
--
-- Lines marked  -- ASSUMED  are not in the SkinSense repo; they follow the
-- standard Supabase pattern. Everything else comes from the app code
-- (lib/services.dart) and supabase/migrations/*.sql.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. public.profiles  (one row per account, same id as auth.users)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.profiles (
  id          uuid PRIMARY KEY
              REFERENCES auth.users (id) ON DELETE CASCADE,   -- ASSUMED: on delete cascade
  full_name   text,
  phone       text,
  birth_date  date,
  gender      text,                                           -- app uses 'male' / 'female'
  created_at  timestamptz NOT NULL DEFAULT now(),             -- ASSUMED: default now()
  updated_at  timestamptz NOT NULL DEFAULT now()              -- ASSUMED: default now(); the app also sets it on update
);

-- ---------------------------------------------------------------------
-- 2. public.scans  (scan history)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.scans (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),  -- ASSUMED: default gen_random_uuid()
  user_id                uuid NOT NULL
                         REFERENCES auth.users (id) ON DELETE CASCADE, -- ASSUMED: on delete cascade
  image_url              text,              -- path in bucket scan-images: <user_id>/<ms>.jpg
  status                 text NOT NULL DEFAULT 'completed',            -- ASSUMED: default; the app always sends 'completed'
  diagnosis              text,
  malignant_probability  real,
  top_class              text,
  class_probabilities    jsonb,
  model_version          text,
  created_at             timestamptz NOT NULL DEFAULT now(),           -- ASSUMED: default now()

  -- Legacy columns from MelanoSense (unused by SkinSense). Kept so the schema
  -- matches the existing project. Delete these 3 lines if you don't need them.
  patient_name           text,
  breslow_class          text,
  stage_probabilities    jsonb,

  -- From migration 20261112000000_on_device_inference.sql
  CONSTRAINT scans_diagnosis_check CHECK (
    diagnosis IS NULL OR diagnosis IN ('cancer_detected', 'not_detected', 'melanoma', 'non_melanoma')
  ),
  CONSTRAINT scans_malignant_probability_check CHECK (
    malignant_probability IS NULL OR malignant_probability BETWEEN 0 AND 1
  ),
  CONSTRAINT scans_class_probabilities_check CHECK (
    class_probabilities IS NULL OR jsonb_typeof(class_probabilities) = 'object'
  )
);

-- ASSUMED: index for the history screen (filter by user, newest first)
CREATE INDEX IF NOT EXISTS scans_user_id_created_at_idx
  ON public.scans (user_id, created_at DESC, id DESC);

-- ---------------------------------------------------------------------
-- 3. Row Level Security
-- ---------------------------------------------------------------------
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scans    ENABLE ROW LEVEL SECURITY;

-- ASSUMED: users can read and update their own profile (the app does both)
DROP POLICY IF EXISTS "profiles_select_own" ON public.profiles;
CREATE POLICY "profiles_select_own" ON public.profiles
  FOR SELECT TO authenticated
  USING (id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "profiles_update_own" ON public.profiles;
CREATE POLICY "profiles_update_own" ON public.profiles
  FOR UPDATE TO authenticated
  USING (id = (SELECT auth.uid()))
  WITH CHECK (id = (SELECT auth.uid()));

-- ASSUMED: users can read their own scans (history + detail screens)
DROP POLICY IF EXISTS "scans_select_own" ON public.scans;
CREATE POLICY "scans_select_own" ON public.scans
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

-- From migration 20261112000000_on_device_inference.sql
DROP POLICY IF EXISTS "scans_insert_own" ON public.scans;
CREATE POLICY "scans_insert_own" ON public.scans
  FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));

-- From migration 20261205000000_delete_own_scans.sql (delete history)
DROP POLICY IF EXISTS "scans_delete_own" ON public.scans;
CREATE POLICY "scans_delete_own" ON public.scans
  FOR DELETE TO authenticated
  USING (user_id = (SELECT auth.uid()));

GRANT SELECT, UPDATE ON public.profiles TO authenticated;   -- ASSUMED
GRANT SELECT, INSERT, DELETE ON public.scans TO authenticated;   -- INSERT/DELETE from migrations; SELECT ASSUMED

-- ---------------------------------------------------------------------
-- 4. Create a profile row automatically on sign-up
--    ASSUMED: the app reads the profile with .single() and updates it,
--    so a row must exist for every user. The original trigger is not in
--    the repo; this is the standard Supabase version.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (id) VALUES (NEW.id)
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ---------------------------------------------------------------------
-- 5. Storage: private bucket for scan photos + policies
-- ---------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public)
VALUES ('scan-images', 'scan-images', false)
ON CONFLICT (id) DO NOTHING;

-- ASSUMED: users can read/list their own photos (needed for signed URLs
-- and for listing files when deleting an account)
DROP POLICY IF EXISTS "scan_images_select_own" ON storage.objects;
CREATE POLICY "scan_images_select_own" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'scan-images'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
  );

-- From migration 20261112000000_on_device_inference.sql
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

-- ---------------------------------------------------------------------
-- 6. Account deletion RPC
--    From migration 20261115000000_delete_own_account.sql (unchanged)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.delete_own_account()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '42501';
  END IF;

  DELETE FROM public.scans WHERE user_id = uid;
  DELETE FROM public.profiles WHERE id = uid;
  DELETE FROM auth.users WHERE id = uid;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_own_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_own_account() TO authenticated;

COMMIT;
