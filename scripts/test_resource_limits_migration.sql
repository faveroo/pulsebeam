-- Run only against a fresh disposable pulsebeam_upgrade_test migrated through 0011.
\set ON_ERROR_STOP on
DO $$ BEGIN
  IF current_database() <> 'pulsebeam_upgrade_test' THEN
    RAISE EXCEPTION 'Refusing to seed a non-upgrade test database';
  END IF;
END $$;
INSERT INTO users(id,username,password_hash)
VALUES ('e3457122-23df-431a-a705-5ae94d8026e1','resource_upgrade_fixture','synthetic_unused');
INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility)
SELECT gen_random_uuid(),'resource upgrade fixture','https://fixture.invalid/',200,60,n<=65,'community'
FROM generate_series(1,101) n;
INSERT INTO service_favorites(user_id,service_id)
SELECT 'e3457122-23df-431a-a705-5ae94d8026e1',id FROM services WHERE name='resource upgrade fixture';
INSERT INTO service_checks(service_id,checked_at,status,http_status,latency_ms)
SELECT id,now()-interval '300 days','up',200,7 FROM services WHERE name='resource upgrade fixture';
\ir ../db/migrations/0012_resource_limits.sql
DO $$
BEGIN
  IF (SELECT count(*) FROM services WHERE name='resource upgrade fixture') <> 101
    OR (SELECT count(*) FROM services WHERE name='resource upgrade fixture' AND enabled) <> 65
    OR (SELECT count(*) FROM service_favorites WHERE user_id='e3457122-23df-431a-a705-5ae94d8026e1') <> 101
    OR (SELECT count(*) FROM service_checks WHERE service_id IN (SELECT id FROM services WHERE name='resource upgrade fixture')) <> 101
    OR (SELECT active FROM public.monitor_admission_count WHERE singleton) <> 65
    OR (SELECT favorites FROM public.favorite_admission_count WHERE user_id='e3457122-23df-431a-a705-5ae94d8026e1') <> 101
  THEN RAISE EXCEPTION 'Legacy over-cap configuration, favorite or history lost'; END IF;
  BEGIN
    INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility)
    VALUES(gen_random_uuid(),'blocked fixture','https://fixture.invalid/',200,60,true,'private');
    RAISE EXCEPTION 'Over-cap active service accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  UPDATE services SET interval_seconds=120
  WHERE name='resource upgrade fixture' AND enabled;
  -- No retention is activated by the migration itself.
  IF (SELECT count(*) FROM service_checks) <> 101 THEN
    RAISE EXCEPTION 'Migration performed implicit retention';
  END IF;
END $$;
