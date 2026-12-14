CREATE TABLE community_comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    service_id UUID NOT NULL REFERENCES services (id),
    author_id UUID NOT NULL REFERENCES users (id),
    body TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT statement_timestamp(),
    rate_bucket TIMESTAMP GENERATED ALWAYS AS (
        date_trunc('minute', created_at AT TIME ZONE 'UTC')
    ) STORED,
    moderated_at TIMESTAMPTZ,
    moderator_id UUID REFERENCES users (id),
    CONSTRAINT community_comments_body CHECK (
        char_length(body) BETWEEN 1 AND 1000 AND body ~ '[^[:space:]]'
    ),
    CONSTRAINT community_comments_rate UNIQUE (author_id, rate_bucket),
    CONSTRAINT community_comments_moderation_pair CHECK (
        (moderated_at IS NULL) = (moderator_id IS NULL)
    )
);

CREATE TABLE community_failure_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    service_id UUID NOT NULL REFERENCES services (id),
    author_id UUID NOT NULL REFERENCES users (id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT statement_timestamp(),
    rate_bucket TIMESTAMP GENERATED ALWAYS AS (
        date_trunc('hour', created_at AT TIME ZONE 'UTC')
    ) STORED,
    moderated_at TIMESTAMPTZ,
    moderator_id UUID REFERENCES users (id),
    CONSTRAINT community_failure_reports_rate UNIQUE (
        service_id, author_id, rate_bucket
    ),
    CONSTRAINT community_reports_moderation_pair CHECK (
        (moderated_at IS NULL) = (moderator_id IS NULL)
    )
);

CREATE INDEX community_comments_public_idx
    ON community_comments (service_id, created_at DESC, id DESC)
    WHERE moderated_at IS NULL;

CREATE INDEX community_comments_moderation_idx
    ON community_comments (created_at DESC, id DESC)
    WHERE moderated_at IS NULL;

CREATE INDEX community_reports_public_idx
    ON community_failure_reports (service_id, created_at DESC)
    WHERE moderated_at IS NULL;

CREATE INDEX community_reports_moderation_idx
    ON community_failure_reports (created_at DESC, id DESC)
    WHERE moderated_at IS NULL;
