-- migrate:up
-- When each person last looked at a circle's shared list: items others added after
-- that are «новые для вас» (blue dot, counter on the tab and in the circle switcher).
CREATE TABLE circle_seen (
    user_id   BIGINT UNSIGNED NOT NULL,
    circle_id BIGINT UNSIGNED NOT NULL,
    seen_at   DATETIME(6)     NOT NULL,
    PRIMARY KEY (user_id, circle_id),
    KEY ix_circle_seen_circle (circle_id),
    CONSTRAINT fk_seen_user   FOREIGN KEY (user_id)   REFERENCES users (id)   ON DELETE CASCADE,
    CONSTRAINT fk_seen_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Everything already in the lists counts as seen, so nobody starts with a wall of «новых».
INSERT INTO circle_seen (user_id, circle_id, seen_at)
SELECT user_id, circle_id, CURRENT_TIMESTAMP(6) FROM circle_members;

-- migrate:down
DROP TABLE circle_seen;
