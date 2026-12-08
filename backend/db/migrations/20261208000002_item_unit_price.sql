-- migrate:up
-- price      = what the whole line costs (used in sums and reports)
-- unit_price = price for one unit, when the user entered it that way; price = quantity × unit_price
ALTER TABLE items ADD COLUMN unit_price DECIMAL(12, 2) NULL AFTER price;

-- migrate:down
ALTER TABLE items DROP COLUMN unit_price;
