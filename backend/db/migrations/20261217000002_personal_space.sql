-- migrate:up
-- «Моё»: a personal circle per user for their own expenses (no members, no invites).
ALTER TABLE circles
    ADD COLUMN kind ENUM('family', 'personal') NOT NULL DEFAULT 'family' AFTER name,
    ADD COLUMN personal_owner_id BIGINT UNSIGNED
        AS (IF(kind = 'personal' AND is_archived = FALSE, owner_id, NULL)) STORED AFTER owner_id,
    ADD UNIQUE KEY ux_circles_one_personal (personal_owner_id);

-- Optional monthly limit per category (warns at 80% and 100%).
ALTER TABLE categories ADD COLUMN monthly_limit DECIMAL(12, 2) NULL AFTER icon;

-- One-tap expenses: «Обед · 25», «Проездной · 3».
CREATE TABLE quick_buttons (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id   BIGINT UNSIGNED NOT NULL,
    user_id     BIGINT UNSIGNED NOT NULL,
    title       VARCHAR(60) NOT NULL,
    category_id BIGINT UNSIGNED NULL,
    amount      DECIMAL(12, 2) NOT NULL,
    sort_order  INT NOT NULL DEFAULT 0,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_quick_buttons_owner (circle_id, user_id, sort_order),
    CONSTRAINT fk_quick_buttons_circle   FOREIGN KEY (circle_id)   REFERENCES circles (id)    ON DELETE CASCADE,
    CONSTRAINT fk_quick_buttons_user     FOREIGN KEY (user_id)     REFERENCES users (id)      ON DELETE CASCADE,
    CONSTRAINT fk_quick_buttons_category FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE SET NULL,
    CONSTRAINT ck_quick_buttons_amount CHECK (amount > 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TRIGGER trg_rt_quick_buttons_insert AFTER INSERT ON quick_buttons
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (NEW.circle_id);
CREATE TRIGGER trg_rt_quick_buttons_update AFTER UPDATE ON quick_buttons
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (NEW.circle_id);
CREATE TRIGGER trg_rt_quick_buttons_delete AFTER DELETE ON quick_buttons
FOR EACH ROW INSERT INTO circle_changes (circle_id) VALUES (OLD.circle_id);

-- migrate:down
DROP TRIGGER IF EXISTS trg_rt_quick_buttons_delete;
DROP TRIGGER IF EXISTS trg_rt_quick_buttons_update;
DROP TRIGGER IF EXISTS trg_rt_quick_buttons_insert;
DROP TABLE quick_buttons;
ALTER TABLE categories DROP COLUMN monthly_limit;
ALTER TABLE circles DROP INDEX ux_circles_one_personal, DROP COLUMN personal_owner_id, DROP COLUMN kind;
