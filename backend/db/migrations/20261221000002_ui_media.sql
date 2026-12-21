-- migrate:up
-- Pictures for banners and the announcement, uploaded in the admin panel. Kept in the database
-- (they are few and small), named by their content's SHA-256, so a published link never changes.
CREATE TABLE ui_images (
    image_key    VARCHAR(80) NOT NULL COMMENT 'sha256 hex + extension, e.g. 3f…a1.png',
    content_type VARCHAR(40) NOT NULL,
    size_bytes   INT UNSIGNED NOT NULL,
    data         MEDIUMBLOB NOT NULL,
    created_by   BIGINT UNSIGNED NULL,
    created_at   DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (image_key),
    CONSTRAINT fk_ui_images_created_by FOREIGN KEY (created_by) REFERENCES users (id) ON DELETE SET NULL
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- How often each banner was shown and tapped, per day. Phones send counts; a view is
-- counted once a day per phone and banner.
CREATE TABLE ui_block_stats (
    day       DATE NOT NULL,
    screen    VARCHAR(40) NOT NULL,
    block_id  VARCHAR(40) NOT NULL,
    views     INT UNSIGNED NOT NULL DEFAULT 0,
    taps      INT UNSIGNED NOT NULL DEFAULT 0,
    PRIMARY KEY (day, screen, block_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- migrate:down
DROP TABLE ui_block_stats;
DROP TABLE ui_images;
