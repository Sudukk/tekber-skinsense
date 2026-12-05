BEGIN;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT t.tgname, t.tgrelid::regclass AS tbl, p.oid::regprocedure AS fn
    FROM pg_trigger t
    JOIN pg_proc p ON p.oid = t.tgfoid
    WHERE t.tgrelid IN ('public.scans'::regclass, 'public.profiles'::regclass)
      AND NOT t.tgisinternal
      AND p.prosrc ~ '(is_currently_connected|device_last_seen_at|device_token|device_uid|public\.devices|\mdevices\M)'
  LOOP
    RAISE NOTICE 'Drop trigger % on % (function %)', r.tgname, r.tbl, r.fn;
    EXECUTE format('DROP TRIGGER %I ON %s', r.tgname, r.tbl);
    EXECUTE format('DROP FUNCTION IF EXISTS %s', r.fn);
  END LOOP;

  FOR r IN
    SELECT p.oid::regprocedure AS fn
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'expire_device_connections'
  LOOP
    RAISE NOTICE 'Drop function %', r.fn;
    EXECUTE format('DROP FUNCTION %s', r.fn);
  END LOOP;
END
$$;

COMMIT;
