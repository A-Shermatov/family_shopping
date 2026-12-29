from datetime import datetime
from decimal import Decimal
from typing import Any

import aiomysql

from app.core.db import execute, execute_many, fetch_all, fetch_one, fetch_value, insert, placeholders

SOURCE_COLUMNS = "id, circle_id, name, icon, sort_order, is_archived"
INCOME_COLUMNS = "id, circle_id, user_id, source_id, amount, currency, title, received_at, note, created_at"


# --- sources -----------------------------------------------------------------


async def count_sources(conn: aiomysql.Connection, circle_id: int) -> int:
    """All sources ever made in the circle, archived included."""
    return int(await fetch_value(conn, "SELECT COUNT(*) FROM income_sources WHERE circle_id = %s", (circle_id,)) or 0)


async def insert_sources(conn: aiomysql.Connection, circle_id: int, rows: list[tuple[str, str | None]]) -> None:
    await execute_many(
        conn,
        "INSERT INTO income_sources (circle_id, name, icon, sort_order) VALUES (%s, %s, %s, %s)",
        [(circle_id, name, icon, i) for i, (name, icon) in enumerate(rows)],
    )


async def list_sources(conn: aiomysql.Connection, circle_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT {SOURCE_COLUMNS} FROM income_sources WHERE circle_id = %s AND is_archived = FALSE "
        "ORDER BY sort_order, id",
        (circle_id,),
    )


async def sources_by_ids(conn: aiomysql.Connection, ids: list[int]) -> dict[int, dict[str, Any]]:
    if not ids:
        return {}
    rows = await fetch_all(
        conn, f"SELECT {SOURCE_COLUMNS} FROM income_sources WHERE id IN ({placeholders(ids)})", tuple(ids)
    )
    return {r["id"]: r for r in rows}


async def get_source(conn: aiomysql.Connection, circle_id: int, source_id: int) -> dict[str, Any] | None:
    return await fetch_one(
        conn,
        f"SELECT {SOURCE_COLUMNS} FROM income_sources WHERE id = %s AND circle_id = %s",
        (source_id, circle_id),
    )


async def next_source_order(conn: aiomysql.Connection, circle_id: int) -> int:
    value = await fetch_value(
        conn, "SELECT COALESCE(MAX(sort_order) + 1, 0) FROM income_sources WHERE circle_id = %s", (circle_id,)
    )
    return int(value or 0)


async def insert_source(conn: aiomysql.Connection, data: dict[str, Any]) -> int:
    cols = list(data.keys())
    return await insert(
        conn,
        f"INSERT INTO income_sources ({', '.join(cols)}) VALUES ({placeholders(cols)})",
        tuple(data[c] for c in cols),
    )


async def update_source(conn: aiomysql.Connection, source_id: int, fields: dict[str, Any]) -> None:
    cols = [k for k in fields if k in {"name", "icon", "sort_order", "is_archived"}]
    if not cols:
        return
    assignments = ", ".join(f"{c} = %s" for c in cols)
    await execute(
        conn, f"UPDATE income_sources SET {assignments} WHERE id = %s", (*[fields[c] for c in cols], source_id)
    )


# --- incomes -----------------------------------------------------------------


async def insert_income(conn: aiomysql.Connection, data: dict[str, Any]) -> int:
    cols = list(data.keys())
    return await insert(
        conn, f"INSERT INTO incomes ({', '.join(cols)}) VALUES ({placeholders(cols)})", tuple(data[c] for c in cols)
    )


async def get_income(conn: aiomysql.Connection, circle_id: int, income_id: int) -> dict[str, Any] | None:
    return await fetch_one(
        conn, f"SELECT {INCOME_COLUMNS} FROM incomes WHERE id = %s AND circle_id = %s", (income_id, circle_id)
    )


async def list_incomes(
    conn: aiomysql.Connection,
    *,
    circle_id: int,
    date_from: datetime | None,
    date_to: datetime | None,
    cursor: int | None,
    limit: int,
) -> list[dict[str, Any]]:
    where = ["circle_id = %s"]
    params: list[Any] = [circle_id]
    if date_from is not None:
        where.append("received_at >= %s")
        params.append(date_from)
    if date_to is not None:
        where.append("received_at < %s")
        params.append(date_to)
    if cursor is not None:
        # Newest operation first; the cursor is the id of the last row seen, so ties on the
        # timestamp are broken by id. A row deleted since then only knows its id.
        at = await fetch_one(conn, "SELECT received_at FROM incomes WHERE id = %s", (cursor,))
        if at is None:
            where.append("id < %s")
            params.append(cursor)
        else:
            where.append("(received_at < %s OR (received_at = %s AND id < %s))")
            params.extend([at["received_at"], at["received_at"], cursor])
    return await fetch_all(
        conn,
        f"SELECT {INCOME_COLUMNS} FROM incomes WHERE {' AND '.join(where)} ORDER BY received_at DESC, id DESC LIMIT %s",
        (*params, limit),
    )


async def delete_income(conn: aiomysql.Connection, income_id: int) -> None:
    await execute(conn, "DELETE FROM incomes WHERE id = %s", (income_id,))


async def first_and_total(conn: aiomysql.Connection, circle_id: int) -> tuple[datetime | None, Decimal]:
    row = await fetch_one(
        conn,
        "SELECT MIN(received_at) AS first_at, COALESCE(SUM(amount), 0) AS total FROM incomes WHERE circle_id = %s",
        (circle_id,),
    )
    if row is None:
        return None, Decimal(0)
    return row["first_at"], Decimal(row["total"])


async def totals_by_source(
    conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime
) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT source_id, SUM(amount) AS amount FROM incomes "
        "WHERE circle_id = %s AND received_at >= %s AND received_at < %s GROUP BY source_id",
        (circle_id, dfrom, dto),
    )


async def sync_stamp(conn: aiomysql.Connection, circle_id: int) -> str:
    row = await fetch_one(
        conn,
        "SELECT (SELECT CONCAT(COUNT(*), ':', COALESCE(MAX(id), 0)) FROM incomes WHERE circle_id = %s) AS i, "
        "       (SELECT CONCAT(COUNT(*), ':', COALESCE(MAX(id), 0), ':', COALESCE(SUM(is_archived), 0)) "
        "        FROM income_sources WHERE circle_id = %s) AS s",
        (circle_id, circle_id),
    )
    return f"{row['i'] if row else ''}|{row['s'] if row else ''}"
