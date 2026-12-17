import gleam/list
import pog
import pulsebeam/infrastructure/postgres/service_repository
import pulsebeam/monitoring/bootstrap
import pulsebeam/service
import support/postgres as test_postgres

pub fn global_admission_and_bounded_snapshot_test() {
  let database = test_postgres.database()
  let assert Error(pog.TransactionRolledBack("rollback")) =
    pog.transaction(database, fn(tx) {
      let assert Ok(_) =
        pog.query("UPDATE services SET enabled=false") |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility) SELECT gen_random_uuid(), 'limits fixture', 'https://fixture.invalid', 200, 60, true, 'private' FROM generate_series(1,64)",
        )
        |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "DO $$ BEGIN BEGIN INSERT INTO public.services(id,name,url,expected_status,interval_seconds,enabled,visibility) VALUES(gen_random_uuid(),'over limit','https://fixture.invalid',200,60,true,'private'); RAISE EXCEPTION 'active cap did not reject'; EXCEPTION WHEN check_violation THEN NULL; END; END $$",
        )
        |> pog.execute(tx)
      let assert Ok(snapshot) = service_repository.monitoring_snapshot(tx)
      assert list.length(snapshot.services) == 64
      let assert Ok(_) =
        pog.query(
          "INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility) VALUES(gen_random_uuid(),'paused fixture','https://fixture.invalid',200,60,false,'private')",
        )
        |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "DO $$ BEGIN BEGIN UPDATE public.services SET enabled=true WHERE name='paused fixture'; RAISE EXCEPTION 'enable cap did not reject'; EXCEPTION WHEN check_violation THEN NULL; END; END $$",
        )
        |> pog.execute(tx)
      Error("rollback")
    })
  Nil
}

pub fn retention_is_bounded_and_preserves_latest_and_incidents_test() {
  let database = test_postgres.database()
  let assert Error(pog.TransactionRolledBack("rollback")) =
    pog.transaction(database, fn(tx) {
      let assert Ok(_) =
        pog.query(
          "INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility) VALUES('13e8d823-2a27-4d97-9f61-7cf481b4f9d8','retention fixture','https://fixture.invalid',200,60,false,'private')",
        )
        |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "INSERT INTO service_checks(service_id,checked_at,status,http_status,latency_ms) SELECT '13e8d823-2a27-4d97-9f61-7cf481b4f9d8', now()-interval '300 days' + n*interval '1 second', 'down',503,10 FROM generate_series(1,501) n",
        )
        |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "DO $$ DECLARE n integer; BEGIN BEGIN PERFORM public.prune_old_service_checks(0); RAISE EXCEPTION 'disabled cap not rejected'; EXCEPTION WHEN OTHERS THEN IF SQLERRM = 'disabled cap not rejected' THEN RAISE; END IF; END; n := public.prune_old_service_checks(220); IF n <> 500 THEN RAISE EXCEPTION 'expected bounded deletion'; END IF; IF (SELECT count(*) FROM public.service_checks WHERE service_id='13e8d823-2a27-4d97-9f61-7cf481b4f9d8') <> 1 THEN RAISE EXCEPTION 'latest check not preserved'; END IF; IF NOT EXISTS (SELECT 1 FROM public.incidents WHERE service_id='13e8d823-2a27-4d97-9f61-7cf481b4f9d8' AND recovered_at IS NULL) THEN RAISE EXCEPTION 'incident deleted'; END IF; END $$",
        )
        |> pog.execute(tx)
      Error("rollback")
    })
  Nil
}

pub fn favorite_limit_preserves_existing_and_rejects_new_test() {
  let database = test_postgres.database()
  let assert Error(pog.TransactionRolledBack("rollback")) =
    pog.transaction(database, fn(tx) {
      let assert Ok(_) =
        pog.query(
          "INSERT INTO users(id,username,password_hash,role) VALUES('74ed8d23-2a27-4d97-9f61-7cf481b4f9d8','limits_follower',crypt('synthetic',gen_salt('bf',4)),'member')",
        )
        |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "INSERT INTO services(id,name,url,expected_status,interval_seconds,enabled,visibility) SELECT gen_random_uuid(), 'favorites limits fixture', 'https://fixture.invalid', 200, 60, false, 'community' FROM generate_series(1,101)",
        )
        |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "INSERT INTO service_favorites(user_id,service_id) SELECT '74ed8d23-2a27-4d97-9f61-7cf481b4f9d8',id FROM services WHERE name='favorites limits fixture' ORDER BY id LIMIT 100",
        )
        |> pog.execute(tx)
      let assert Ok(_) =
        pog.query(
          "DO $$ BEGIN INSERT INTO public.service_favorites(user_id,service_id) SELECT user_id,service_id FROM public.service_favorites WHERE user_id='74ed8d23-2a27-4d97-9f61-7cf481b4f9d8' LIMIT 1 ON CONFLICT DO NOTHING; BEGIN INSERT INTO public.service_favorites(user_id,service_id) SELECT '74ed8d23-2a27-4d97-9f61-7cf481b4f9d8', id FROM public.services WHERE name='favorites limits fixture' ORDER BY id DESC LIMIT 1; RAISE EXCEPTION 'favorite cap did not reject'; EXCEPTION WHEN check_violation THEN NULL; END; END $$",
        )
        |> pog.execute(tx)
      Error("rollback")
    })
  Nil
}

pub fn programmatic_bootstrap_starts_at_most_64_pipelines_test() {
  let assert Ok(config) =
    service.new("Synthetic", "http://localhost", 200, 60, service.Private)
  let assert Ok(started) =
    bootstrap.start_enabled_services(
      list.repeat(config, 100),
      fn(_) { Ok(Nil) },
      fn(_) { Nil },
    )
  assert list.length(started) == 64
}
