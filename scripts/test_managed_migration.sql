-- Regression fixture: run only on a fresh disposable database migrated
-- through 0010, as the DB owner. The test rolls back all changes.
\set ON_ERROR_STOP on
BEGIN;
INSERT INTO users (id, username, password_hash) VALUES
('f3b80869-2236-4db8-a4e2-2a55308a06f1','egress_fixture','unused_fixture');
INSERT INTO services (id,name,url,expected_status,interval_seconds,visibility,owner_id,enabled) VALUES
('f3b80869-2236-4db8-a4e2-2a55308a06f2','Owner','https://fixture.invalid/',200,60,'private','f3b80869-2236-4db8-a4e2-2a55308a06f1',true),
('f3b80869-2236-4db8-a4e2-2a55308a06f3','Shared','https://fixture.invalid/shared',200,60,'community',NULL,true),
('f3b80869-2236-4db8-a4e2-2a55308a06f4','Archived','https://fixture.invalid/archived',200,60,'private',NULL,false);
INSERT INTO service_checks (service_id,checked_at,status,http_status,latency_ms,error_reason) VALUES
('f3b80869-2236-4db8-a4e2-2a55308a06f2',NOW(),'down',200,83,'json_mismatch');
\ir ../db/migrations/0011_managed_egress.sql
DO $$
BEGIN
  IF (SELECT count(*) FROM services WHERE managed AND id IN (
    'f3b80869-2236-4db8-a4e2-2a55308a06f2',
    'f3b80869-2236-4db8-a4e2-2a55308a06f3',
    'f3b80869-2236-4db8-a4e2-2a55308a06f4')) <> 3 THEN
    RAISE EXCEPTION 'Ambiguous legacy provenance was not managed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM service_checks WHERE service_id='f3b80869-2236-4db8-a4e2-2a55308a06f2' AND error_reason='json_mismatch' AND http_status=200 AND latency_ms=83)
    THEN RAISE EXCEPTION 'Legacy history not preserved'; END IF;
  BEGIN
    UPDATE services SET managed=false WHERE id='f3b80869-2236-4db8-a4e2-2a55308a06f2';
    RAISE EXCEPTION 'Owner monitor became trusted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  INSERT INTO service_checks (service_id,checked_at,status,error_reason)
  VALUES ('f3b80869-2236-4db8-a4e2-2a55308a06f2',NOW(),'down','destination_denied');
END $$;
ROLLBACK;
