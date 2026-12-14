CREATE TABLE status_upgrade_default (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  was_published boolean NOT NULL
);

INSERT INTO status_upgrade_default (was_published)
SELECT EXISTS (SELECT 1 FROM services WHERE visibility = 'community');
