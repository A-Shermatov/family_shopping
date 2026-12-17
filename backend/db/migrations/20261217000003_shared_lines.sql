-- migrate:up
-- «Кто кому должен» per position: only the lines marked shared are split.
ALTER TABLE expense_items ADD COLUMN is_shared BOOLEAN NOT NULL DEFAULT TRUE AFTER allocated_amount;

-- The part of the expense that is split equally (0 — only the payer's).
ALTER TABLE expenses ADD COLUMN shared_amount DECIMAL(12, 2) NOT NULL DEFAULT 0 AFTER is_shared;
UPDATE expenses SET shared_amount = IF(is_shared, amount, 0);

-- migrate:down
ALTER TABLE expenses DROP COLUMN shared_amount;
ALTER TABLE expense_items DROP COLUMN is_shared;
