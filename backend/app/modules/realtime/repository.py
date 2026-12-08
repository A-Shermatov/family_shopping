from datetime import datetime
from typing import Any

import aiomysql

from app.core.db import execute, fetch_all, fetch_value


async def last_change_id(conn: aiomysql.Connection) -> int:
    return int(await fetch_value(conn, "SELECT COALESCE(MAX(id), 0) FROM circle_changes") or 0)


async def changes_after(conn: aiomysql.Connection, after_id: int, limit: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT id, circle_id, user_id FROM circle_changes WHERE id > %s ORDER BY id LIMIT %s",
        (after_id, limit),
    )


async def delete_older_than(conn: aiomysql.Connection, moment: datetime) -> None:
    await execute(conn, "DELETE FROM circle_changes WHERE created_at < %s", (moment,))
