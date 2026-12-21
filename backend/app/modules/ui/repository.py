import json
from typing import Any

import aiomysql

from app.core.db import execute, fetch_all, fetch_one, fetch_value, insert

_COLUMNS = (
    "id, status, revision, schema_version, body, note, created_by, created_at, updated_at, published_by, published_at"
)


def _decode(row: dict[str, Any] | None) -> dict[str, Any] | None:
    if row is not None and isinstance(row["body"], str | bytes):
        row["body"] = json.loads(row["body"])
    return row


async def published(conn: aiomysql.Connection) -> dict[str, Any] | None:
    return _decode(await fetch_one(conn, f"SELECT {_COLUMNS} FROM ui_versions WHERE status = 'published' LIMIT 1"))


async def newest_draft(conn: aiomysql.Connection) -> dict[str, Any] | None:
    return _decode(
        await fetch_one(
            conn,
            f"SELECT {_COLUMNS} FROM ui_versions WHERE status = 'draft' ORDER BY updated_at DESC, id DESC LIMIT 1",
        )
    )


async def get(conn: aiomysql.Connection, version_id: int, *, for_update: bool = False) -> dict[str, Any] | None:
    lock = " FOR UPDATE" if for_update else ""
    return _decode(await fetch_one(conn, f"SELECT {_COLUMNS} FROM ui_versions WHERE id = %s{lock}", (version_id,)))


async def list_versions(conn: aiomysql.Connection, limit: int) -> list[dict[str, Any]]:
    rows = await fetch_all(conn, f"SELECT {_COLUMNS} FROM ui_versions ORDER BY id DESC LIMIT %s", (limit,))
    return [_decode(r) for r in rows]  # type: ignore[misc]


async def create(
    conn: aiomysql.Connection, *, body: dict[str, Any], schema_version: int, note: str | None, user_id: int
) -> int:
    return await insert(
        conn,
        "INSERT INTO ui_versions (status, schema_version, body, note, created_by) VALUES ('draft', %s, %s, %s, %s)",
        (schema_version, json.dumps(body), note, user_id),
    )


async def update_draft(
    conn: aiomysql.Connection, version_id: int, *, body: dict[str, Any], schema_version: int, note: str | None
) -> None:
    await execute(
        conn,
        "UPDATE ui_versions SET body = %s, schema_version = %s, note = %s WHERE id = %s AND status = 'draft'",
        (json.dumps(body), schema_version, note, version_id),
    )


async def delete_draft(conn: aiomysql.Connection, version_id: int) -> int:
    return await execute(conn, "DELETE FROM ui_versions WHERE id = %s AND status = 'draft'", (version_id,))


async def lock_published(conn: aiomysql.Connection) -> int:
    """Next revision number. Locks the published rows so two publications can't race."""
    await fetch_all(conn, "SELECT id FROM ui_versions WHERE status = 'published' FOR UPDATE")
    return int(await fetch_value(conn, "SELECT COALESCE(MAX(revision), 0) + 1 FROM ui_versions") or 1)


async def archive_published(conn: aiomysql.Connection) -> None:
    await execute(conn, "UPDATE ui_versions SET status = 'archived' WHERE status = 'published'")


async def publish(conn: aiomysql.Connection, version_id: int, *, revision: int, user_id: int) -> None:
    await execute(
        conn,
        "UPDATE ui_versions SET status = 'published', revision = %s, published_by = %s, "
        "published_at = CURRENT_TIMESTAMP(6) WHERE id = %s",
        (revision, user_id, version_id),
    )


async def trim_archived(conn: aiomysql.Connection, keep: int) -> None:
    """Old published versions are history; the last ``keep`` are enough to roll back to."""
    rows = await fetch_all(
        conn,
        "SELECT id FROM ui_versions WHERE status = 'archived' ORDER BY revision DESC LIMIT 1000 OFFSET %s",
        (keep,),
    )
    for r in rows:
        await execute(conn, "DELETE FROM ui_versions WHERE id = %s", (r["id"],))


# --- pictures and banner stats ---------------------------------------------------


async def save_image(conn: aiomysql.Connection, *, key: str, content_type: str, data: bytes, user_id: int) -> None:
    """The same picture uploaded twice keeps one row (the key is its hash)."""
    await execute(
        conn,
        "INSERT IGNORE INTO ui_images (image_key, content_type, size_bytes, data, created_by) "
        "VALUES (%s, %s, %s, %s, %s)",
        (key, content_type, len(data), data, user_id),
    )


async def get_image(conn: aiomysql.Connection, key: str) -> dict[str, Any] | None:
    return await fetch_one(conn, "SELECT content_type, data FROM ui_images WHERE image_key = %s", (key,))


async def add_stats(conn: aiomysql.Connection, day: Any, rows: list[tuple[str, str, int, int]]) -> None:
    for screen, block_id, views, taps in rows:
        await execute(
            conn,
            "INSERT INTO ui_block_stats (day, screen, block_id, views, taps) VALUES (%s, %s, %s, %s, %s) AS new "
            "ON DUPLICATE KEY UPDATE views = ui_block_stats.views + new.views, taps = ui_block_stats.taps + new.taps",
            (day, screen, block_id, views, taps),
        )


async def stats_since(conn: aiomysql.Connection, day: Any) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT screen, block_id, CAST(SUM(views) AS UNSIGNED) AS views, CAST(SUM(taps) AS UNSIGNED) AS taps "
        "FROM ui_block_stats WHERE day >= %s GROUP BY screen, block_id ORDER BY screen, block_id",
        (day,),
    )
