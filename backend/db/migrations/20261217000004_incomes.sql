-- migrate:up
-- «Моё»: money coming in (зарплата, подарок, долг, …) so the app can show what is left.

-- Where the money came from. Per circle (only «Моё» uses them), created on the spot like categories.
CREATE TABLE income_sources (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id   BIGINT UNSIGNED NOT NULL,
    name        VARCHAR(60) NOT NULL,
    icon        VARCHAR(32) CHARACTER SET ascii NULL,
    sort_order  INT NOT NULL DEFAULT 0,
    is_archived BOOLEAN NOT NULL DEFAULT FALSE,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_income_sources_circle (circle_id, is_archived, sort_order),
    CONSTRAINT fk_income_sources_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE incomes (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id   BIGINT UNSIGNED NOT NULL,
    user_id     BIGINT UNSIGNED NOT NULL,
    source_id   BIGINT UNSIGNED NULL,
    amount      DECIMAL(12, 2) NOT NULL,
    currency    CHAR(3) CHARACTER SET ascii NOT NULL,
    title       VARCHAR(200) NULL,
    received_at DATETIME(6) NOT NULL,
    note        VARCHAR(500) NULL,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_incomes_circle_received (circle_id, received_at),
    CONSTRAINT fk_incomes_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE,
    CONSTRAINT fk_incomes_user   FOREIGN KEY (user_id)   REFERENCES users (id)   ON DELETE CASCADE,
    CONSTRAINT fk_incomes_source FOREIGN KEY (source_id) REFERENCES income_sources (id) ON DELETE SET NULL,
    CONSTRAINT ck_incomes_amount CHECK (amount > 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TRIGGER trg_rt_incomes_insert AFTER INSERT ON incomes
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (NEW.circle_id);
CREATE TRIGGER trg_rt_incomes_update AFTER UPDATE ON incomes
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (NEW.circle_id);
CREATE TRIGGER trg_rt_incomes_delete AFTER DELETE ON incomes
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (OLD.circle_id);

CREATE TRIGGER trg_rt_income_sources_insert AFTER INSERT ON income_sources
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (NEW.circle_id);
CREATE TRIGGER trg_rt_income_sources_update AFTER UPDATE ON income_sources
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (NEW.circle_id);
CREATE TRIGGER trg_rt_income_sources_delete AFTER DELETE ON income_sources
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (OLD.circle_id);

-- migrate:down
DROP TRIGGER IF EXISTS trg_rt_income_sources_delete;
DROP TRIGGER IF EXISTS trg_rt_income_sources_update;
DROP TRIGGER IF EXISTS trg_rt_income_sources_insert;
DROP TRIGGER IF EXISTS trg_rt_incomes_delete;
DROP TRIGGER IF EXISTS trg_rt_incomes_update;
DROP TRIGGER IF EXISTS trg_rt_incomes_insert;
DROP TABLE incomes;
DROP TABLE income_sources;
