#!/bin/sh
# Creates .env from .env.example with freshly generated passwords and JWT secret.
# Safe to run again: an existing .env is never overwritten.
set -e
cd "$(dirname "$0")/.."

if [ -f .env ]; then
    echo ".env уже есть — ничего не меняю."
    exit 0
fi

rand() {
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -hex "$1"
    else
        head -c "$1" /dev/urandom | od -An -tx1 | tr -d ' \n'
    fi
}

sed \
    -e "s/^MYSQL_PASSWORD=.*/MYSQL_PASSWORD=$(rand 16)/" \
    -e "s/^MYSQL_ROOT_PASSWORD=.*/MYSQL_ROOT_PASSWORD=$(rand 16)/" \
    -e "s/^JWT_SECRET=.*/JWT_SECRET=$(rand 32)/" \
    .env.example > .env
chmod 600 .env
echo "Создан .env с новыми паролями и секретом."
if [ "$(uname -m)" = aarch64 ] && [ "$(awk '/MemTotal/ {print $2}' /proc/meminfo)" -lt 2000000 ]; then
    echo 'COMPOSE_FILE=docker-compose.yml:docker-compose.pi.yml' >> .env
    echo "Похоже на Raspberry Pi: включены готовые arm64-образы и экономный MySQL (docker-compose.pi.yml)."
fi
