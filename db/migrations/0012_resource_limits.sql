BEGIN;
-- Counter-row updates serialize concurrent admission even at stronger
-- transaction isolation, while existing excess rows remain intact.
CREATE TABLE public.monitor_admission_count (
  singleton boolean PRIMARY KEY CHECK (singleton),
  active bigint NOT NULL CHECK (active >= 0)
);
LOCK TABLE public.services IN SHARE ROW EXCLUSIVE MODE;
INSERT INTO public.monitor_admission_count
SELECT true, count(*) FROM public.services WHERE enabled;

CREATE FUNCTION public.enforce_active_service_limit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE old_active boolean := false; new_active boolean := false;
BEGIN
  IF TG_OP <> 'INSERT' THEN old_active := OLD.enabled; END IF;
  IF TG_OP <> 'DELETE' THEN new_active := NEW.enabled; END IF;
  IF new_active AND NOT old_active THEN
    UPDATE public.monitor_admission_count SET active = active + 1
    WHERE singleton AND active < 64;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Active service limit (64) reached' USING ERRCODE = '23514', CONSTRAINT = 'pulsebeam_active_service_limit', DETAIL = 'Configured active service budget reached';
    END IF;
  ELSIF old_active AND NOT new_active THEN
    UPDATE public.monitor_admission_count SET active = active - 1 WHERE singleton;
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.enforce_active_service_limit() FROM PUBLIC;
CREATE TRIGGER enforce_active_service_limit
AFTER INSERT OR UPDATE OF enabled OR DELETE ON public.services
FOR EACH ROW EXECUTE FUNCTION public.enforce_active_service_limit();

CREATE TABLE public.favorite_admission_count (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  favorites bigint NOT NULL CHECK (favorites >= 0)
);
LOCK TABLE public.service_favorites IN SHARE ROW EXCLUSIVE MODE;
INSERT INTO public.favorite_admission_count
SELECT user_id, count(*) FROM public.service_favorites GROUP BY user_id;

CREATE FUNCTION public.enforce_favorite_limit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.user_id = NEW.user_id THEN RETURN NULL; END IF;
  IF TG_OP <> 'INSERT' THEN
    UPDATE public.favorite_admission_count SET favorites = favorites - 1
    WHERE user_id = OLD.user_id;
  END IF;
  IF TG_OP <> 'DELETE' THEN
    INSERT INTO public.favorite_admission_count(user_id, favorites)
    VALUES (NEW.user_id, 0) ON CONFLICT DO NOTHING;
    UPDATE public.favorite_admission_count SET favorites = favorites + 1
    WHERE user_id = NEW.user_id AND favorites < 100;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Favorite limit (100) reached' USING ERRCODE = '23514', CONSTRAINT = 'pulsebeam_favorite_limit', DETAIL = 'Configured favorite budget reached';
    END IF;
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION public.enforce_favorite_limit() FROM PUBLIC;
CREATE TRIGGER enforce_favorite_limit
AFTER INSERT OR UPDATE OF user_id OR DELETE ON public.service_favorites
FOR EACH ROW EXECUTE FUNCTION public.enforce_favorite_limit();

CREATE INDEX idx_service_checks_retention ON public.service_checks (checked_at, id);

-- The monitor retains INSERT-only access to the history table. This narrow
-- routine permits only bounded removal of old observations, never recent
-- observations, current incident state, or the last observation of a service.
CREATE FUNCTION public.prune_old_service_checks(retain_days integer)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE removed integer;
BEGIN
  IF retain_days IS NULL OR retain_days < 220 OR retain_days > 36500 THEN
    RAISE EXCEPTION 'Invalid history retention interval';
  END IF;
  WITH expired AS (
    SELECT c.id FROM public.service_checks c
    WHERE c.checked_at < now() - make_interval(days => retain_days)
      AND EXISTS (SELECT 1 FROM public.service_checks newer
        WHERE newer.service_id = c.service_id
        AND (newer.checked_at, newer.id) > (c.checked_at, c.id))
      AND NOT EXISTS (SELECT 1 FROM public.incident_check_state st
        WHERE st.check_id = c.id)
    ORDER BY c.checked_at, c.id LIMIT 500 FOR UPDATE OF c SKIP LOCKED
  )
  DELETE FROM public.service_checks WHERE id IN (SELECT id FROM expired);
  GET DIAGNOSTICS removed = ROW_COUNT;
  RETURN removed;
END;
$$;
REVOKE ALL ON FUNCTION public.prune_old_service_checks(integer) FROM PUBLIC;

COMMIT;
