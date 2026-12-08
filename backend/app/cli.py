"""Maintenance commands, run inside the api container.

docker compose exec api python -m app.cli create-admin +992901234567 "Имя"   # asks for a password
docker compose exec api python -m app.cli make-admin +992901234567            # existing user -> admin
"""

import argparse
import asyncio
import getpass
import os
import sys

from app.core.config import get_settings
from app.core.db import db
from app.core.phone import normalize_phone
from app.core.security import hash_password
from app.modules.users import service as users_service


async def make_admin(phone_raw: str) -> int:
    phone = normalize_phone(phone_raw)
    await db.connect(get_settings())
    try:
        async with db.transaction() as conn:
            user = await users_service.get_by_phone(conn, phone)
            if user is None:
                print(f'Пользователь {phone} не найден. Создайте его: create-admin {phone} "Имя"', file=sys.stderr)
                return 1
            await users_service.set_platform_admin(conn, user["id"], True)
        print(f"{user['name']} ({phone}) теперь администратор платформы.")
        return 0
    finally:
        await db.disconnect()


async def create_admin(phone_raw: str, name: str, password: str) -> int:
    phone = normalize_phone(phone_raw)
    if len(password) < 8:
        print("Пароль должен быть не короче 8 символов.", file=sys.stderr)
        return 1
    await db.connect(get_settings())
    try:
        async with db.transaction() as conn:
            user = await users_service.get_by_phone(conn, phone)
            if user is None:
                user_id = await users_service.create_user(
                    conn, phone=phone, name=name, password_hash=hash_password(password), email=None
                )
                print(f"Создан пользователь {name} ({phone}).")
            else:
                user_id = user["id"]
                await users_service.set_password_hash(conn, user_id, hash_password(password))
                print(f"Пользователь {phone} уже был — пароль обновлён.")
            await users_service.set_platform_admin(conn, user_id, True)
        print("Права администратора платформы выданы. Вход: /admin/")
        return 0
    finally:
        await db.disconnect()


def _read_password() -> str:
    # ADMIN_PASSWORD lets scripts and CI create the admin without a terminal.
    from_env = os.environ.get("ADMIN_PASSWORD")
    if from_env:
        return from_env
    first = getpass.getpass("Пароль: ")
    if getpass.getpass("Повторите пароль: ") != first:
        print("Пароли не совпадают.", file=sys.stderr)
        raise SystemExit(1)
    return first


def main() -> int:
    parser = argparse.ArgumentParser(prog="python -m app.cli")
    sub = parser.add_subparsers(dest="command", required=True)
    create = sub.add_parser("create-admin", help="создать администратора платформы (или сделать им и сменить пароль)")
    create.add_argument("phone")
    create.add_argument("name")
    make = sub.add_parser("make-admin", help="выдать права администратора существующему пользователю")
    make.add_argument("phone")
    args = parser.parse_args()
    if args.command == "create-admin":
        return asyncio.run(create_admin(args.phone, args.name, _read_password()))
    if args.command == "make-admin":
        return asyncio.run(make_admin(args.phone))
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
