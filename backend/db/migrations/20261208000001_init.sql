-- migrate:up

-- ---------------------------------------------------------------------------
-- users: identity is the phone number (E.164, unique). Email is optional.
-- ---------------------------------------------------------------------------
CREATE TABLE users (
    id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    phone             VARCHAR(20)  CHARACTER SET ascii NOT NULL,
    phone_verified_at DATETIME(6)  NULL,
    email             VARCHAR(255) NULL,
    name              VARCHAR(100) NOT NULL,
    avatar_url        VARCHAR(500) NULL,
    password_hash     VARCHAR(255) NOT NULL,
    is_platform_admin BOOLEAN      NOT NULL DEFAULT FALSE,
    is_blocked        BOOLEAN      NOT NULL DEFAULT FALSE,
    blocked_reason    VARCHAR(255) NULL,
    token_version     INT UNSIGNED NOT NULL DEFAULT 0,
    theme             ENUM('system', 'light', 'dark') NOT NULL DEFAULT 'system',
    last_seen_at      DATETIME(6)  NULL,
    created_at        DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    updated_at        DATETIME(6)  NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    UNIQUE KEY uq_users_phone (phone),
    UNIQUE KEY uq_users_email (email),
    KEY ix_users_created_at (created_at),
    KEY ix_users_last_seen_at (last_seen_at)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE user_notification_settings (
    user_id        BIGINT UNSIGNED NOT NULL,
    urgent_items   BOOLEAN NOT NULL DEFAULT TRUE,
    items_taken    BOOLEAN NOT NULL DEFAULT TRUE,
    items_bought   BOOLEAN NOT NULL DEFAULT TRUE,
    join_requests  BOOLEAN NOT NULL DEFAULT TRUE,
    weekly_report  BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (user_id),
    CONSTRAINT fk_uns_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Personal labels: "for me this user is «Папа»". Visible only to owner_user_id.
CREATE TABLE user_aliases (
    owner_user_id  BIGINT UNSIGNED NOT NULL,
    target_user_id BIGINT UNSIGNED NOT NULL,
    alias          VARCHAR(50) NOT NULL,
    updated_at     DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (owner_user_id, target_user_id),
    CONSTRAINT fk_alias_owner  FOREIGN KEY (owner_user_id)  REFERENCES users (id) ON DELETE CASCADE,
    CONSTRAINT fk_alias_target FOREIGN KEY (target_user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------------------------
-- auth: one-time SMS codes and refresh tokens (stored as SHA-256 hashes)
-- ---------------------------------------------------------------------------
CREATE TABLE phone_codes (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    phone       VARCHAR(20) CHARACTER SET ascii NOT NULL,
    purpose     ENUM('register', 'reset_password') NOT NULL,
    code_hash   CHAR(64) CHARACTER SET ascii NOT NULL,
    attempts    TINYINT UNSIGNED NOT NULL DEFAULT 0,
    expires_at  DATETIME(6) NOT NULL,
    consumed_at DATETIME(6) NULL,
    ip_address  VARCHAR(45) NULL,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_phone_codes_lookup (phone, purpose, created_at)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE refresh_tokens (
    id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id        BIGINT UNSIGNED NOT NULL,
    token_hash     CHAR(64) CHARACTER SET ascii NOT NULL,
    device_info    VARCHAR(255) NULL,
    expires_at     DATETIME(6) NOT NULL,
    revoked_at     DATETIME(6) NULL,
    replaced_by_id BIGINT UNSIGNED NULL,
    created_at     DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    UNIQUE KEY uq_refresh_tokens_hash (token_hash),
    KEY ix_refresh_tokens_user (user_id, revoked_at),
    CONSTRAINT fk_refresh_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------------------------
-- circles
-- ---------------------------------------------------------------------------
CREATE TABLE circles (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name        VARCHAR(100) NOT NULL,
    currency    CHAR(3) CHARACTER SET ascii NOT NULL,
    owner_id    BIGINT UNSIGNED NOT NULL,
    is_archived BOOLEAN NOT NULL DEFAULT FALSE,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    updated_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_circles_owner (owner_id),
    CONSTRAINT fk_circles_owner FOREIGN KEY (owner_id) REFERENCES users (id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- role: owner (one per circle) / admin (approves join requests) / member.
-- blocked_until: member is suspended until this moment (set only by the owner).
CREATE TABLE circle_members (
    id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id        BIGINT UNSIGNED NOT NULL,
    user_id          BIGINT UNSIGNED NOT NULL,
    role             ENUM('owner', 'admin', 'member') NOT NULL DEFAULT 'member',
    can_view_reports BOOLEAN NOT NULL DEFAULT FALSE,
    blocked_until    DATETIME(6) NULL,
    blocked_reason   VARCHAR(255) NULL,
    joined_at        DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    UNIQUE KEY uq_circle_members (circle_id, user_id),
    KEY ix_circle_members_user (user_id),
    CONSTRAINT fk_cm_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE,
    CONSTRAINT fk_cm_user   FOREIGN KEY (user_id)   REFERENCES users (id)   ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE circle_invites (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id   BIGINT UNSIGNED NOT NULL,
    code        VARCHAR(16) CHARACTER SET ascii NOT NULL,
    created_by  BIGINT UNSIGNED NOT NULL,
    expires_at  DATETIME(6) NOT NULL,
    max_uses    INT UNSIGNED NULL,
    uses_count  INT UNSIGNED NOT NULL DEFAULT 0,
    revoked_at  DATETIME(6) NULL,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    UNIQUE KEY uq_circle_invites_code (code),
    KEY ix_circle_invites_circle (circle_id),
    CONSTRAINT fk_ci_circle  FOREIGN KEY (circle_id)  REFERENCES circles (id) ON DELETE CASCADE,
    CONSTRAINT fk_ci_creator FOREIGN KEY (created_by) REFERENCES users (id)   ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Anyone can invite; joining creates a request that the owner or an admin approves.
-- pending_key makes "one pending request per user per circle" enforceable by a UNIQUE key.
CREATE TABLE circle_join_requests (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id   BIGINT UNSIGNED NOT NULL,
    user_id     BIGINT UNSIGNED NOT NULL,
    invite_id   BIGINT UNSIGNED NULL,
    status      ENUM('pending', 'approved', 'rejected', 'cancelled') NOT NULL DEFAULT 'pending',
    pending_key TINYINT GENERATED ALWAYS AS (IF(status = 'pending', 1, NULL)) STORED,
    decided_by  BIGINT UNSIGNED NULL,
    decided_at  DATETIME(6) NULL,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    UNIQUE KEY uq_join_requests_pending (circle_id, user_id, pending_key),
    KEY ix_join_requests_circle (circle_id, status),
    KEY ix_join_requests_user (user_id, status),
    CONSTRAINT fk_jr_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE,
    CONSTRAINT fk_jr_user   FOREIGN KEY (user_id)   REFERENCES users (id)   ON DELETE CASCADE,
    CONSTRAINT fk_jr_invite FOREIGN KEY (invite_id) REFERENCES circle_invites (id) ON DELETE SET NULL
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------------------------
-- items (requests for goods and services)
-- ---------------------------------------------------------------------------
CREATE TABLE categories (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id   BIGINT UNSIGNED NULL,               -- NULL = global system category
    name        VARCHAR(60) NOT NULL,
    item_type   ENUM('product', 'service', 'both') NOT NULL DEFAULT 'both',
    color       CHAR(7) CHARACTER SET ascii NULL,
    icon        VARCHAR(32) CHARACTER SET ascii NULL,
    sort_order  INT NOT NULL DEFAULT 0,
    is_archived BOOLEAN NOT NULL DEFAULT FALSE,
    created_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_categories_circle (circle_id),
    CONSTRAINT fk_categories_circle FOREIGN KEY (circle_id) REFERENCES circles (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- source: request   = put into the shared pool
--         personal  = a member's own wish, kept in their own list
--         unplanned = bought without any request (created already purchased)
CREATE TABLE items (
    id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id        BIGINT UNSIGNED NOT NULL,
    title            VARCHAR(200) NOT NULL,
    item_type        ENUM('product', 'service') NOT NULL DEFAULT 'product',
    quantity         DECIMAL(10, 3) NULL,
    unit             VARCHAR(20) NULL,
    category_id      BIGINT UNSIGNED NULL,
    note             VARCHAR(500) NULL,
    is_urgent        BOOLEAN NOT NULL DEFAULT FALSE,
    price            DECIMAL(12, 2) NULL,
    preferred_place  VARCHAR(120) NULL,
    source           ENUM('request', 'personal', 'unplanned') NOT NULL DEFAULT 'request',
    status           ENUM('open', 'assigned', 'purchased', 'cancelled') NOT NULL DEFAULT 'open',
    created_by       BIGINT UNSIGNED NOT NULL,
    assignee_id      BIGINT UNSIGNED NULL,
    assigned_at      DATETIME(6) NULL,
    carry_over_count INT UNSIGNED NOT NULL DEFAULT 0,
    purchased_at     DATETIME(6) NULL,
    created_at       DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    updated_at       DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_items_circle_status (circle_id, status, created_at),
    KEY ix_items_assignee (assignee_id, status),
    KEY ix_items_created_at (created_at),
    CONSTRAINT fk_items_circle   FOREIGN KEY (circle_id)   REFERENCES circles (id)    ON DELETE CASCADE,
    CONSTRAINT fk_items_category FOREIGN KEY (category_id) REFERENCES categories (id) ON DELETE SET NULL,
    CONSTRAINT fk_items_creator  FOREIGN KEY (created_by)  REFERENCES users (id),
    CONSTRAINT fk_items_assignee FOREIGN KEY (assignee_id) REFERENCES users (id)      ON DELETE SET NULL
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------------------------
-- expenses
-- ---------------------------------------------------------------------------
CREATE TABLE expenses (
    id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    circle_id       BIGINT UNSIGNED NOT NULL,
    paid_by_user_id BIGINT UNSIGNED NOT NULL,
    title           VARCHAR(200) NULL,
    amount          DECIMAL(12, 2) NOT NULL,
    currency        CHAR(3) CHARACTER SET ascii NOT NULL,
    category_id     BIGINT UNSIGNED NULL,
    place           VARCHAR(120) NULL,
    receipt_path    VARCHAR(500) NULL,
    spent_at        DATETIME(6) NOT NULL,
    note            VARCHAR(500) NULL,
    is_deleted      BOOLEAN NOT NULL DEFAULT FALSE,
    created_at      DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_expenses_circle_spent (circle_id, is_deleted, spent_at),
    KEY ix_expenses_payer (paid_by_user_id),
    KEY ix_expenses_created_at (created_at),
    CONSTRAINT fk_expenses_circle   FOREIGN KEY (circle_id)       REFERENCES circles (id)    ON DELETE CASCADE,
    CONSTRAINT fk_expenses_payer    FOREIGN KEY (paid_by_user_id) REFERENCES users (id),
    CONSTRAINT fk_expenses_category FOREIGN KEY (category_id)     REFERENCES categories (id) ON DELETE SET NULL,
    CONSTRAINT ck_expenses_amount CHECK (amount > 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE expense_items (
    expense_id       BIGINT UNSIGNED NOT NULL,
    item_id          BIGINT UNSIGNED NOT NULL,
    allocated_amount DECIMAL(12, 2) NULL,
    PRIMARY KEY (expense_id, item_id),
    UNIQUE KEY uq_expense_items_item (item_id),
    CONSTRAINT fk_ei_expense FOREIGN KEY (expense_id) REFERENCES expenses (id) ON DELETE CASCADE,
    CONSTRAINT fk_ei_item    FOREIGN KEY (item_id)    REFERENCES items (id)    ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------------------------
-- push notifications: device tokens + transactional outbox processed by the worker
-- ---------------------------------------------------------------------------
CREATE TABLE device_tokens (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id      BIGINT UNSIGNED NOT NULL,
    token        VARCHAR(512) CHARACTER SET ascii NOT NULL,
    platform     ENUM('android', 'ios', 'web') NOT NULL,
    created_at   DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    last_seen_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    UNIQUE KEY uq_device_tokens_token (token),
    KEY ix_device_tokens_user (user_id),
    CONSTRAINT fk_device_tokens_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE notification_outbox (
    id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id         BIGINT UNSIGNED NOT NULL,
    kind            VARCHAR(40) CHARACTER SET ascii NOT NULL,
    title           VARCHAR(200) NOT NULL,
    body            VARCHAR(500) NOT NULL,
    data_json       JSON NULL,
    status          ENUM('pending', 'sent', 'failed', 'skipped') NOT NULL DEFAULT 'pending',
    attempts        TINYINT UNSIGNED NOT NULL DEFAULT 0,
    next_attempt_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    last_error      VARCHAR(500) NULL,
    created_at      DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    sent_at         DATETIME(6) NULL,
    PRIMARY KEY (id),
    KEY ix_outbox_pending (status, next_attempt_at),
    CONSTRAINT fk_outbox_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------------------------
-- platform administration
-- ---------------------------------------------------------------------------
CREATE TABLE platform_settings (
    setting_key VARCHAR(64) CHARACTER SET ascii NOT NULL,
    value_json  JSON NOT NULL,
    updated_by  BIGINT UNSIGNED NULL,
    updated_at  DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (setting_key)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE admin_audit_logs (
    id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    admin_user_id BIGINT UNSIGNED NOT NULL,
    action        VARCHAR(64) CHARACTER SET ascii NOT NULL,
    target_type   VARCHAR(32) CHARACTER SET ascii NOT NULL,
    target_id     BIGINT UNSIGNED NULL,
    payload_json  JSON NULL,
    ip_address    VARCHAR(45) NULL,
    created_at    DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    PRIMARY KEY (id),
    KEY ix_audit_created (created_at),
    KEY ix_audit_target (target_type, target_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- The audit log is append-only.
CREATE TRIGGER trg_audit_no_update BEFORE UPDATE ON admin_audit_logs
FOR EACH ROW SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'admin_audit_logs is append-only';

CREATE TRIGGER trg_audit_no_delete BEFORE DELETE ON admin_audit_logs
FOR EACH ROW SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'admin_audit_logs is append-only';

-- ---------------------------------------------------------------------------
-- seed data
-- ---------------------------------------------------------------------------
INSERT INTO platform_settings (setting_key, value_json) VALUES
    ('max_circle_members',   '30'),
    ('max_circles_per_user', '10'),
    ('receipts_enabled',     'true'),
    ('export_enabled',       'true');

INSERT INTO categories (circle_id, name, item_type, color, icon, sort_order) VALUES
    (NULL, 'Продукты',          'product', '#3BA55C', 'basket',   10),
    (NULL, 'Молочное',          'product', '#4C7BE0', 'milk',     20),
    (NULL, 'Овощи и фрукты',    'product', '#5FAE3E', 'apple',    30),
    (NULL, 'Мясо и рыба',       'product', '#D9534F', 'meat',     40),
    (NULL, 'Выпечка',           'product', '#E0A030', 'bread',    50),
    (NULL, 'Бытовая химия',     'product', '#2BA3A3', 'drop',     60),
    (NULL, 'Гигиена',           'product', '#7C8CE0', 'soap',     70),
    (NULL, 'Детское',           'product', '#E07AB8', 'baby',     80),
    (NULL, 'Аптека',            'both',    '#E06A45', 'pill',     90),
    (NULL, 'Связь и интернет',  'service', '#8E5BE0', 'wifi',    100),
    (NULL, 'Коммунальные',      'service', '#3E8ED0', 'home',    110),
    (NULL, 'Ремонт',            'service', '#C0603A', 'wrench',  120),
    (NULL, 'Транспорт',         'service', '#6B7A8F', 'car',     130),
    (NULL, 'Другое',            'both',    '#8A968E', 'dots',    999);

-- migrate:down
DROP TRIGGER IF EXISTS trg_audit_no_delete;
DROP TRIGGER IF EXISTS trg_audit_no_update;
DROP TABLE IF EXISTS admin_audit_logs;
DROP TABLE IF EXISTS platform_settings;
DROP TABLE IF EXISTS notification_outbox;
DROP TABLE IF EXISTS device_tokens;
DROP TABLE IF EXISTS expense_items;
DROP TABLE IF EXISTS expenses;
DROP TABLE IF EXISTS items;
DROP TABLE IF EXISTS categories;
DROP TABLE IF EXISTS circle_join_requests;
DROP TABLE IF EXISTS circle_invites;
DROP TABLE IF EXISTS circle_members;
DROP TABLE IF EXISTS circles;
DROP TABLE IF EXISTS refresh_tokens;
DROP TABLE IF EXISTS phone_codes;
DROP TABLE IF EXISTS user_aliases;
DROP TABLE IF EXISTS user_notification_settings;
DROP TABLE IF EXISTS users;
