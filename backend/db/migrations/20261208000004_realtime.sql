-- migrate:up
-- Realtime: every change of a circle's data leaves a tiny row here (written by
-- triggers, so changes made by the API, the worker or the admin panel are all
-- seen). Each API process reads new rows once a second and tells the phones
-- connected over WebSocket which circle changed. Old rows are removed by the worker.
CREATE TABLE circle_changes (
    id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id  BIGINT UNSIGNED NOT NULL,
    user_id    BIGINT UNSIGNED NULL COMMENT 'set when this user joined/left/was blocked: their circle list changed',
    created_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_circle_changes_created (created_at)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TRIGGER trg_rt_items_insert AFTER INSERT ON items
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_items_update AFTER UPDATE ON items
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_items_delete AFTER DELETE ON items
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (OLD.circle_id, NULL);

CREATE TRIGGER trg_rt_expenses_insert AFTER INSERT ON expenses
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_expenses_update AFTER UPDATE ON expenses
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_settlements_insert AFTER INSERT ON settlements
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_settlements_update AFTER UPDATE ON settlements
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_recurring_items_insert AFTER INSERT ON recurring_items
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_recurring_items_update AFTER UPDATE ON recurring_items
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_recurring_items_delete AFTER DELETE ON recurring_items
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (OLD.circle_id, NULL);

CREATE TRIGGER trg_rt_circle_members_insert AFTER INSERT ON circle_members
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NEW.user_id);

CREATE TRIGGER trg_rt_circle_members_update AFTER UPDATE ON circle_members
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NEW.user_id);

CREATE TRIGGER trg_rt_circle_members_delete AFTER DELETE ON circle_members
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (OLD.circle_id, OLD.user_id);

CREATE TRIGGER trg_rt_circle_join_requests_insert AFTER INSERT ON circle_join_requests
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_circle_join_requests_update AFTER UPDATE ON circle_join_requests
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_circle_invites_insert AFTER INSERT ON circle_invites
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_circle_invites_update AFTER UPDATE ON circle_invites
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.circle_id, NULL);

CREATE TRIGGER trg_rt_circles_update AFTER UPDATE ON circles
FOR EACH ROW INSERT INTO circle_changes (circle_id, user_id) VALUES (NEW.id, NULL);

-- migrate:down
DROP TRIGGER IF EXISTS trg_rt_items_insert;
DROP TRIGGER IF EXISTS trg_rt_items_update;
DROP TRIGGER IF EXISTS trg_rt_items_delete;
DROP TRIGGER IF EXISTS trg_rt_expenses_insert;
DROP TRIGGER IF EXISTS trg_rt_expenses_update;
DROP TRIGGER IF EXISTS trg_rt_settlements_insert;
DROP TRIGGER IF EXISTS trg_rt_settlements_update;
DROP TRIGGER IF EXISTS trg_rt_recurring_items_insert;
DROP TRIGGER IF EXISTS trg_rt_recurring_items_update;
DROP TRIGGER IF EXISTS trg_rt_recurring_items_delete;
DROP TRIGGER IF EXISTS trg_rt_circle_members_insert;
DROP TRIGGER IF EXISTS trg_rt_circle_members_update;
DROP TRIGGER IF EXISTS trg_rt_circle_members_delete;
DROP TRIGGER IF EXISTS trg_rt_circle_join_requests_insert;
DROP TRIGGER IF EXISTS trg_rt_circle_join_requests_update;
DROP TRIGGER IF EXISTS trg_rt_circle_invites_insert;
DROP TRIGGER IF EXISTS trg_rt_circle_invites_update;
DROP TRIGGER IF EXISTS trg_rt_circles_update;
DROP TABLE IF EXISTS circle_changes;
