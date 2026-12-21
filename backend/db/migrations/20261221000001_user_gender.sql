-- migrate:up
-- Optional gender, so texts about people read «добавил» / «добавила».
-- NULL = not set: such texts keep the neutral «добавил(а)».
ALTER TABLE users
    ADD COLUMN gender ENUM('male', 'female') NULL AFTER name;

-- migrate:down
ALTER TABLE users DROP COLUMN gender;
