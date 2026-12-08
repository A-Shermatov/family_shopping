#!/bin/sh
# Runs once, on the first start of an empty MySQL volume: a separate database for the test suite.
mysql -uroot -p"$MYSQL_ROOT_PASSWORD" <<SQL
CREATE DATABASE IF NOT EXISTS family_shopping_test CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
GRANT ALL PRIVILEGES ON family_shopping_test.* TO '$MYSQL_USER'@'%';
FLUSH PRIVILEGES;
SQL
