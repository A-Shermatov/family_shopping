-- migrate:up
-- «Удалить аккаунт» (Google Play requires it): the row stays so shared purchases in family
-- circles keep their payer, but phone, email, name and password are wiped and deleted_at is set.
ALTER TABLE users ADD COLUMN deleted_at DATETIME(6) NULL AFTER blocked_reason;

-- migrate:down
ALTER TABLE users DROP COLUMN deleted_at;
