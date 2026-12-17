-- migrate:up
-- Circle categories and a member renaming themselves also reach the phones live.
CREATE TRIGGER trg_rt_categories_insert AFTER INSERT ON categories
FOR EACH ROW INSERT INTO circle_changes (circle_id) SELECT NEW.circle_id FROM DUAL WHERE NEW.circle_id IS NOT NULL;

CREATE TRIGGER trg_rt_categories_update AFTER UPDATE ON categories
FOR EACH ROW INSERT INTO circle_changes (circle_id) SELECT NEW.circle_id FROM DUAL WHERE NEW.circle_id IS NOT NULL;

CREATE TRIGGER trg_rt_categories_delete AFTER DELETE ON categories
FOR EACH ROW INSERT INTO circle_changes (circle_id) SELECT OLD.circle_id FROM DUAL WHERE OLD.circle_id IS NOT NULL;

-- Only a real name change (users is also updated by last_seen on every request).
CREATE TRIGGER trg_rt_users_name AFTER UPDATE ON users
FOR EACH ROW INSERT INTO circle_changes (circle_id)
SELECT circle_id FROM circle_members WHERE user_id = NEW.id AND NOT (NEW.name <=> OLD.name);

-- migrate:down
DROP TRIGGER IF EXISTS trg_rt_users_name;
DROP TRIGGER IF EXISTS trg_rt_categories_delete;
DROP TRIGGER IF EXISTS trg_rt_categories_update;
DROP TRIGGER IF EXISTS trg_rt_categories_insert;
