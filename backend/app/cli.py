"""Maintenance commands.

python -m app.cli make-admin +992901234567   # give platform admin rights to a registered user
"""

import argparse
import asyncio
import sys

from app.core.config import get_settings
from app.core.db import db
from app.core.phone import normalize_phone
from app.modules.users import service as users_service


async def make_admin(phone_raw: str) -> int:
    phone = normalize_phone(phone_raw)
    await db.connect(get_settings())
    try:
        async with db.transaction() as conn:
            user = await users_service.get_by_phone(conn, phone)
            if user is None:
                print(f"Пользователь {phone} не найден — сначала зарегистрируйтесь в приложении.", file=sys.stderr)
                return 1
            await users_service.set_platform_admin(conn, user["id"], True)
        print(f"{user['name']} ({phone}) теперь администратор платформы.")
        return 0
    finally:
        await db.disconnect()


def main() -> int:
    parser = argparse.ArgumentParser(prog="python -m app.cli")
    sub = parser.add_subparsers(dest="command", required=True)
    admin = sub.add_parser("make-admin", help="выдать права администратора платформы")
    admin.add_argument("phone")
    args = parser.parse_args()
    if args.command == "make-admin":
        return asyncio.run(make_admin(args.phone))
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
