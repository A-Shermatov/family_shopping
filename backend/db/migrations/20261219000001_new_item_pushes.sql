-- migrate:up
-- Push «Мама добавил(а): Молоко» to the circle when something is added to the shared list.
ALTER TABLE user_notification_settings
    ADD COLUMN new_items   BOOLEAN NOT NULL DEFAULT TRUE AFTER urgent_items,
    ADD COLUMN quiet_hours BOOLEAN NOT NULL DEFAULT TRUE COMMENT '23:00–07:00: new-item pushes wait until morning' AFTER weekly_report;

-- Pushes about the same thing (one person adding to one circle) are merged while
-- still waiting in the outbox, and replace each other on the phone (Android tag).
ALTER TABLE notification_outbox
    ADD COLUMN collapse_key VARCHAR(100) CHARACTER SET ascii NULL AFTER data_json,
    ADD KEY ix_outbox_collapse (user_id, collapse_key, status);

-- migrate:down
-- The new index also served the user_id foreign key, so give it its own one back first.
ALTER TABLE notification_outbox ADD KEY fk_outbox_user (user_id), DROP KEY ix_outbox_collapse, DROP COLUMN collapse_key;
ALTER TABLE user_notification_settings DROP COLUMN quiet_hours, DROP COLUMN new_items;
