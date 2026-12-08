"""Platform-wide limits and feature flags (table ``platform_settings``).

Kept separate from ``service.py`` so that any module can read a limit without
importing the whole admin module.
"""

import json
from typing import Any

import aiomysql

from app.core.db import execute, fetch_all, fetch_one

DEFAULTS: dict[str, Any] = {
    "max_circle_members": 30,
    "max_circles_per_user": 10,
    "receipts_enabled": True,
    "export_enabled": True,
}


async def get_setting(conn: aiomysql.Connection, key: str) -> Any:
    row = await fetch_one(conn, "SELECT value_json FROM platform_settings WHERE setting_key = %s", (key,))
    if row is None:
        return DEFAULTS.get(key)
    value = row["value_json"]
    return json.loads(value) if isinstance(value, str | bytes) else value


async def all_settings(conn: aiomysql.Connection) -> dict[str, Any]:
    result = dict(DEFAULTS)
    for row in await fetch_all(conn, "SELECT setting_key, value_json FROM platform_settings"):
        value = row["value_json"]
        result[row["setting_key"]] = json.loads(value) if isinstance(value, str | bytes) else value
    return result


async def set_setting(conn: aiomysql.Connection, key: str, value: Any, admin_id: int) -> None:
    await execute(
        conn,
        "INSERT INTO platform_settings (setting_key, value_json, updated_by) VALUES (%s, %s, %s) "
        "ON DUPLICATE KEY UPDATE value_json = VALUES(value_json), updated_by = VALUES(updated_by)",
        (key, json.dumps(value), admin_id),
    )
