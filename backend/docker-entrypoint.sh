#!/bin/sh
# Applies pending SQL migrations (dbmate) and then starts the given command.
set -e

if [ "${RUN_MIGRATIONS:-1}" = "1" ]; then
    : "${DATABASE_URL:?DATABASE_URL is required to run migrations}"
    dbmate --wait --wait-timeout 90s --migrations-dir /app/db/migrations --no-dump-schema up
fi

exec "$@"
