BEGIN;

-- Serialize migration backfill with check writes. Application insert permissions
-- should not include updates/deletes to historical service_checks.
LOCK TABLE service_checks IN SHARE ROW EXCLUSIVE MODE;

CREATE TABLE incident_check_state (
    service_id UUID PRIMARY KEY REFERENCES services(id) ON DELETE CASCADE,
    checked_at TIMESTAMPTZ NOT NULL,
    check_id BIGINT NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('up', 'down'))
);

CREATE TABLE incidents (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id UUID NOT NULL REFERENCES services(id) ON DELETE CASCADE,
    started_at TIMESTAMPTZ NOT NULL,
    recovered_at TIMESTAMPTZ,
    CHECK (recovered_at IS NULL OR recovered_at >= started_at)
);
CREATE UNIQUE INDEX incidents_one_open ON incidents (service_id)
    WHERE recovered_at IS NULL;
CREATE INDEX incidents_history ON incidents (service_id, started_at DESC, id DESC);

CREATE TABLE service_favorites (
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    service_id UUID NOT NULL REFERENCES services(id) ON DELETE CASCADE,
    PRIMARY KEY (user_id, service_id)
);
CREATE INDEX service_favorites_subscribers ON service_favorites (service_id, user_id);

CREATE TABLE incident_alerts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    incident_id BIGINT NOT NULL REFERENCES incidents(id) ON DELETE CASCADE,
    phase TEXT NOT NULL CHECK (phase IN ('down', 'recovered')),
    occurred_at TIMESTAMPTZ NOT NULL,
    read_at TIMESTAMPTZ,
    UNIQUE (user_id, incident_id, phase)
);
CREATE INDEX incident_alerts_inbox ON incident_alerts (user_id, occurred_at DESC, id DESC);

-- Existing data provides a watermark; reconstruct only current active
-- outages. Avoid sending retroactive alerts for pre-migration checks.
INSERT INTO incident_check_state(service_id, checked_at, check_id, status)
SELECT DISTINCT ON (service_id) service_id, checked_at, id, status
FROM service_checks
ORDER BY service_id, checked_at DESC, id DESC;

INSERT INTO incidents(service_id, started_at)
SELECT state.service_id, first_down.checked_at
FROM incident_check_state state
LEFT JOIN LATERAL (
    SELECT checked_at, id FROM service_checks
    WHERE service_id = state.service_id AND status = 'up'
    ORDER BY checked_at DESC, id DESC LIMIT 1
) last_up ON TRUE
JOIN LATERAL (
    SELECT checked_at FROM service_checks
    WHERE service_id = state.service_id AND status = 'down'
        AND (last_up.id IS NULL OR (checked_at, id) > (last_up.checked_at, last_up.id))
    ORDER BY checked_at, id LIMIT 1
) first_down ON TRUE
WHERE state.status = 'down';

CREATE FUNCTION track_incident_from_check() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    previous incident_check_state%ROWTYPE;
    changed_incident BIGINT;
    event_phase TEXT;
BEGIN
    -- The conflict/update row lock serializes state transitions for one service.
    -- A matching NEW.id in the state means this is the first observed check.
    INSERT INTO incident_check_state(service_id, checked_at, check_id, status)
    VALUES (NEW.service_id, NEW.checked_at, NEW.id, NEW.status)
    ON CONFLICT (service_id) DO NOTHING;

    SELECT state.* INTO STRICT previous FROM incident_check_state state
    WHERE service_id = NEW.service_id FOR UPDATE;

    IF (NEW.checked_at, NEW.id) < (previous.checked_at, previous.check_id) THEN
        -- Keep late checks in observability history but do not rewrite an
        -- incident or send misleading retroactive notifications.
        RETURN NEW;
    END IF;

    IF NEW.id = previous.check_id OR NEW.status <> previous.status THEN
        IF NEW.status = 'down' THEN
            INSERT INTO incidents(service_id, started_at)
            VALUES (NEW.service_id, NEW.checked_at)
            ON CONFLICT (service_id) WHERE recovered_at IS NULL DO NOTHING
            RETURNING id INTO changed_incident;
            event_phase := 'down';
        ELSE
            UPDATE incidents SET recovered_at = NEW.checked_at
            WHERE service_id = NEW.service_id AND recovered_at IS NULL
            RETURNING id INTO changed_incident;
            event_phase := 'recovered';
        END IF;
    END IF;

    UPDATE incident_check_state SET
        checked_at = NEW.checked_at, check_id = NEW.id, status = NEW.status
    WHERE service_id = NEW.service_id;

    IF changed_incident IS NOT NULL THEN
        INSERT INTO incident_alerts(user_id, incident_id, phase, occurred_at)
        SELECT f.user_id, changed_incident, event_phase, NEW.checked_at
        FROM service_favorites f
        JOIN services s ON s.id = f.service_id AND s.visibility = 'community'
        WHERE f.service_id = NEW.service_id
        ON CONFLICT (user_id, incident_id, phase) DO NOTHING;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER service_check_incidents
AFTER INSERT ON service_checks FOR EACH ROW EXECUTE FUNCTION track_incident_from_check();

COMMIT;
