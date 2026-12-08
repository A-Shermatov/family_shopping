-- migrate:up
-- Monthly budget and the opt-in «кто кому должен» mode.
ALTER TABLE circles
    ADD COLUMN monthly_budget DECIMAL(12, 2) NULL AFTER currency,
    ADD COLUMN track_balances BOOLEAN NOT NULL DEFAULT FALSE AFTER monthly_budget;

-- Shared expenses are split equally between the members of the circle.
ALTER TABLE expenses ADD COLUMN is_shared BOOLEAN NOT NULL DEFAULT TRUE AFTER note;

-- «Я вернул маме 50 смн».
CREATE TABLE settlements (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id    BIGINT UNSIGNED NOT NULL,
    from_user_id BIGINT UNSIGNED NOT NULL,
    to_user_id   BIGINT UNSIGNED NOT NULL,
    amount       DECIMAL(12, 2) NOT NULL,
    note         VARCHAR(255) NULL,
    created_by   BIGINT UNSIGNED NOT NULL,
    created_at   DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    is_deleted   BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (id),
    KEY ix_settlements_circle (circle_id, is_deleted, created_at),
    CONSTRAINT fk_settlements_circle FOREIGN KEY (circle_id)    REFERENCES circles (id) ON DELETE CASCADE,
    CONSTRAINT fk_settlements_from   FOREIGN KEY (from_user_id) REFERENCES users (id),
    CONSTRAINT fk_settlements_to     FOREIGN KEY (to_user_id)   REFERENCES users (id),
    CONSTRAINT fk_settlements_by     FOREIGN KEY (created_by)   REFERENCES users (id),
    CONSTRAINT ck_settlements_amount CHECK (amount > 0),
    CONSTRAINT ck_settlements_people CHECK (from_user_id <> to_user_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Repeating purchases and payments: the worker adds an item when it is due.
CREATE TABLE recurring_items (
    id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id       BIGINT UNSIGNED NOT NULL,
    created_by      BIGINT UNSIGNED NOT NULL,
    title           VARCHAR(200) NOT NULL,
    item_type       ENUM('product', 'service') NOT NULL DEFAULT 'product',
    quantity        DECIMAL(10, 3) NULL,
    unit            VARCHAR(20) NULL,
    category_id     BIGINT UNSIGNED NULL,
    note            VARCHAR(500) NULL,
    price           DECIMAL(12, 2) NULL,
    unit_price      DECIMAL(12, 2) NULL,
    preferred_place VARCHAR(120) NULL,
    personal        BOOLEAN NOT NULL DEFAULT FALSE,
    period          ENUM('day', 'week', 'month') NOT NULL,
    every_n         SMALLINT UNSIGNED NOT NULL DEFAULT 1,
    next_run_on     DATE NOT NULL,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_recurring_due (is_active, next_run_on),
    KEY ix_recurring_circle (circle_id),
    CONSTRAINT fk_recurring_circle   FOREIGN KEY (circle_id)   REFERENCES circles (id)    ON DELETE CASCADE,
    CONSTRAINT fk_recurring_user     FOREIGN KEY (created_by)  REFERENCES users (id)      ON DELETE CASCADE,
    CONSTRAINT fk_recurring_category FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE SET NULL,
    CONSTRAINT ck_recurring_every CHECK (every_n BETWEEN 1 AND 365)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- migrate:down
DROP TABLE recurring_items;
DROP TABLE settlements;
ALTER TABLE expenses DROP COLUMN is_shared;
ALTER TABLE circles DROP COLUMN track_balances, DROP COLUMN monthly_budget;
