-- migrate:up
-- Backend-driven UI: the app's theme (and later its screens) set from the admin panel.
-- Each saved change is a version. Drafts have no revision; publishing gives a version the
-- next revision number, and exactly one version is published at a time. Rolling back
-- publishes a copy of an old version under a new revision, so phones always see a change.
CREATE TABLE ui_versions (
    id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    status         ENUM('draft', 'published', 'archived') NOT NULL DEFAULT 'draft',
    revision       INT UNSIGNED NULL COMMENT 'set when published; grows with every publication',
    schema_version SMALLINT UNSIGNED NOT NULL COMMENT 'the app schema this body needs',
    body           JSON NOT NULL,
    note           VARCHAR(200) NULL,
    created_by     BIGINT UNSIGNED NULL,
    created_at     DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    updated_at     DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    published_by   BIGINT UNSIGNED NULL,
    published_at   DATETIME(6) NULL,
    PRIMARY KEY (id),
    UNIQUE KEY ux_ui_versions_revision (revision),
    KEY ix_ui_versions_status (status, id),
    CONSTRAINT fk_ui_versions_created_by   FOREIGN KEY (created_by)   REFERENCES users (id) ON DELETE SET NULL,
    CONSTRAINT fk_ui_versions_published_by FOREIGN KEY (published_by) REFERENCES users (id) ON DELETE SET NULL
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- migrate:down
DROP TABLE ui_versions;
