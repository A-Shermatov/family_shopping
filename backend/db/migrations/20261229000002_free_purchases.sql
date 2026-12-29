-- migrate:up
-- A purchase can cost 0: the things were given, or someone else paid for them.
ALTER TABLE expenses DROP CHECK ck_expenses_amount;
ALTER TABLE expenses ADD CONSTRAINT ck_expenses_amount CHECK (amount >= 0);

-- migrate:down
-- Fails while a purchase of 0 exists, so nothing is lost by going back.
ALTER TABLE expenses DROP CHECK ck_expenses_amount;
ALTER TABLE expenses ADD CONSTRAINT ck_expenses_amount CHECK (amount > 0);
