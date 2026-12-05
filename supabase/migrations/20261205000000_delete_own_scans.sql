BEGIN;

-- Lets a signed-in user delete their own scan history (one, several or all).
-- Photos in the scan-images bucket are removed by the app through the Storage
-- API after the rows are deleted (policy scan_images_delete_own).
DROP POLICY IF EXISTS "scans_delete_own" ON public.scans;
CREATE POLICY "scans_delete_own" ON public.scans
  FOR DELETE TO authenticated
  USING (user_id = (SELECT auth.uid()));

GRANT DELETE ON public.scans TO authenticated;

COMMIT;
