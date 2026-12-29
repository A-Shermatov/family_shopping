from typing import Any

import aiomysql

from app.core.db import execute, execute_many, fetch_all, fetch_one, fetch_value, insert, placeholders

# --- categories --------------------------------------------------------------

CATEGORY_COLUMNS = "id, circle_id, name, item_type, color, icon, monthly_limit, sort_order, is_archived"


async def list_categories(
    conn: aiomysql.Connection, circle_id: int | None, own_only: bool = False
) -> list[dict[str, Any]]:
    if own_only:
        return await fetch_all(
            conn,
            f"SELECT {CATEGORY_COLUMNS} FROM categories WHERE circle_id = %s AND is_archived = FALSE "
            "ORDER BY sort_order, name",
            (circle_id,),
        )
    if circle_id is None:
        return await fetch_all(
            conn, f"SELECT {CATEGORY_COLUMNS} FROM categories WHERE circle_id IS NULL ORDER BY sort_order, name"
        )
    return await fetch_all(
        conn,
        f"SELECT {CATEGORY_COLUMNS} FROM categories "
        "WHERE (circle_id IS NULL OR circle_id = %s) AND is_archived = FALSE "
        "ORDER BY circle_id IS NOT NULL, sort_order, name",
        (circle_id,),
    )


async def get_category(conn: aiomysql.Connection, category_id: int) -> dict[str, Any] | None:
    return await fetch_one(conn, f"SELECT {CATEGORY_COLUMNS} FROM categories WHERE id = %s", (category_id,))


async def create_category(
    conn: aiomysql.Connection,
    *,
    circle_id: int | None,
    name: str,
    item_type: str,
    color: str | None,
    icon: str | None,
    sort_order: int = 500,
    monthly_limit: Any = None,
) -> int:
    return await insert(
        conn,
        "INSERT INTO categories (circle_id, name, item_type, color, icon, monthly_limit, sort_order) "
        "VALUES (%s, %s, %s, %s, %s, %s, %s)",
        (circle_id, name, item_type, color, icon, monthly_limit, sort_order),
    )


async def update_category(conn: aiomysql.Connection, category_id: int, fields: dict[str, Any]) -> None:
    cols = [
        k for k in fields if k in {"name", "item_type", "color", "icon", "monthly_limit", "sort_order", "is_archived"}
    ]
    if not cols:
        return
    assignments = ", ".join(f"{c} = %s" for c in cols)
    await execute(conn, f"UPDATE categories SET {assignments} WHERE id = %s", (*[fields[c] for c in cols], category_id))


async def categories_by_ids(conn: aiomysql.Connection, ids: list[int]) -> dict[int, dict[str, Any]]:
    if not ids:
        return {}
    rows = await fetch_all(
        conn, f"SELECT {CATEGORY_COLUMNS} FROM categories WHERE id IN ({placeholders(ids)})", tuple(ids)
    )
    return {r["id"]: r for r in rows}


# --- items -------------------------------------------------------------------

ITEM_COLUMNS = (
    "id, circle_id, title, item_type, quantity, unit, category_id, note, is_urgent, price, unit_price, "
    "preferred_place, source, status, created_by, assignee_id, assigned_at, carry_over_count, purchased_at, created_at"
)


async def list_items(
    conn: aiomysql.Connection,
    *,
    circle_id: int,
    viewer_id: int,
    statuses: list[str],
    assignee_id: int | None,
    item_type: str | None,
    urgent: bool | None,
    cursor: int | None,
    limit: int,
) -> list[dict[str, Any]]:
    # Someone's personal wishes are visible only to them.
    where = [
        "circle_id = %s",
        f"status IN ({placeholders(statuses)})",
        "(source <> 'personal' OR created_by = %s)",
    ]
    params: list[Any] = [circle_id, *statuses, viewer_id]
    if assignee_id is not None:
        where.append("assignee_id = %s")
        params.append(assignee_id)
    if item_type is not None:
        where.append("item_type = %s")
        params.append(item_type)
    if urgent is not None:
        where.append("is_urgent = %s")
        params.append(urgent)
    if cursor is not None:
        where.append("id < %s")
        params.append(cursor)
    return await fetch_all(
        conn,
        f"SELECT {ITEM_COLUMNS} FROM items WHERE {' AND '.join(where)} ORDER BY id DESC LIMIT %s",
        (*params, limit),
    )


async def list_summary(
    conn: aiomysql.Connection, circle_id: int, viewer_id: int, day_start: Any, day_end: Any
) -> dict[str, Any]:
    """Counts of the shared list (open + taken), the same rows ``list_items`` shows by default."""
    return await fetch_one(
        conn,
        "SELECT COALESCE(SUM(status = 'open'), 0) AS open, "
        "COALESCE(SUM(status = 'open' AND is_urgent), 0) AS urgent, "
        "COALESCE(SUM(IF(status = 'open', price, 0)), 0) AS open_sum, "
        "COALESCE(SUM(status = 'assigned' AND source <> 'personal'), 0) AS taken, "
        "COALESCE(SUM(source <> 'personal' AND created_at >= %s AND created_at < %s), 0) AS added_today "
        "FROM items WHERE circle_id = %s AND status IN ('open', 'assigned') "
        "AND (source <> 'personal' OR created_by = %s)",
        (day_start, day_end, circle_id, viewer_id),
    )


async def get_item(
    conn: aiomysql.Connection, circle_id: int, item_id: int, for_update: bool = False
) -> dict[str, Any] | None:
    sql = f"SELECT {ITEM_COLUMNS} FROM items WHERE id = %s AND circle_id = %s"
    if for_update:
        sql += " FOR UPDATE"
    return await fetch_one(conn, sql, (item_id, circle_id))


async def get_items(conn: aiomysql.Connection, item_ids: list[int]) -> list[dict[str, Any]]:
    if not item_ids:
        return []
    return await fetch_all(
        conn, f"SELECT {ITEM_COLUMNS} FROM items WHERE id IN ({placeholders(item_ids)}) ORDER BY id", tuple(item_ids)
    )


async def create_item(conn: aiomysql.Connection, data: dict[str, Any]) -> int:
    cols = list(data.keys())
    return await insert(
        conn,
        f"INSERT INTO items ({', '.join(cols)}) VALUES ({placeholders(cols)})",
        tuple(data[c] for c in cols),
    )


async def update_item(conn: aiomysql.Connection, item_id: int, fields: dict[str, Any]) -> None:
    allowed = {
        "title",
        "item_type",
        "quantity",
        "unit",
        "category_id",
        "note",
        "is_urgent",
        "price",
        "unit_price",
        "preferred_place",
    }
    cols = [k for k in fields if k in allowed]
    if not cols:
        return
    assignments = ", ".join(f"{c} = %s" for c in cols)
    await execute(conn, f"UPDATE items SET {assignments} WHERE id = %s", (*[fields[c] for c in cols], item_id))


async def lock_items(conn: aiomysql.Connection, circle_id: int, item_ids: list[int]) -> list[dict[str, Any]]:
    """SELECT ... FOR UPDATE on the given items of the circle (row locks until commit)."""
    return await fetch_all(
        conn,
        f"SELECT id, status, source, assignee_id, created_by, price FROM items "
        f"WHERE circle_id = %s AND id IN ({placeholders(item_ids)}) ORDER BY id FOR UPDATE",
        (circle_id, *item_ids),
    )


async def lock_open_items(conn: aiomysql.Connection, circle_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT id, status, source, assignee_id, created_by, price FROM items "
        "WHERE circle_id = %s AND status = 'open' ORDER BY id FOR UPDATE",
        (circle_id,),
    )


async def lock_assigned_to(conn: aiomysql.Connection, circle_id: int, user_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT id, status, source, assignee_id, created_by, price FROM items "
        "WHERE circle_id = %s AND assignee_id = %s AND status = 'assigned' ORDER BY id FOR UPDATE",
        (circle_id, user_id),
    )


async def assign(conn: aiomysql.Connection, item_ids: list[int], user_id: int) -> None:
    await execute(
        conn,
        f"UPDATE items SET status = 'assigned', assignee_id = %s, assigned_at = NOW(6) "
        f"WHERE id IN ({placeholders(item_ids)}) AND status = 'open'",
        (user_id, *item_ids),
    )


async def return_to_pool(conn: aiomysql.Connection, item_ids: list[int], carry_over: bool) -> None:
    """assigned -> open. A personal wish that is released becomes a normal shared request."""
    if not item_ids:
        return
    await execute(
        conn,
        f"UPDATE items SET status = 'open', assignee_id = NULL, assigned_at = NULL, source = 'request', "
        f"carry_over_count = carry_over_count + %s "
        f"WHERE id IN ({placeholders(item_ids)}) AND status = 'assigned'",
        (1 if carry_over else 0, *item_ids),
    )


async def set_categories(conn: aiomysql.Connection, changes: list[tuple[int | None, int]]) -> None:
    """(category_id, item_id) pairs: the category chosen for each item at checkout."""
    if changes:
        await execute_many(conn, "UPDATE items SET category_id = %s WHERE id = %s", changes)


async def mark_bought(conn: aiomysql.Connection, lines: list[dict[str, Any]], user_id: int) -> None:
    """purchased + what was actually bought. A new sum without a unit price drops the old unit price."""
    await execute_many(
        conn,
        "UPDATE items SET status = 'purchased', purchased_at = NOW(6), assignee_id = %s, "
        "price = COALESCE(%s, price), quantity = COALESCE(%s, quantity), unit = COALESCE(%s, unit), "
        "unit_price = CASE WHEN %s IS NOT NULL THEN %s WHEN %s IS NOT NULL THEN NULL ELSE unit_price END "
        "WHERE id = %s",
        [
            (
                user_id,
                ln["price"],
                ln["quantity"],
                ln["unit"],
                ln["unit_price"],
                ln["unit_price"],
                ln["price"],
                ln["id"],
            )
            for ln in lines
        ],
    )


async def set_cancelled(conn: aiomysql.Connection, item_ids: list[int]) -> None:
    if not item_ids:
        return
    await execute(
        conn,
        f"UPDATE items SET status = 'cancelled', assignee_id = NULL "
        f"WHERE id IN ({placeholders(item_ids)}) AND status IN ('open', 'assigned')",
        tuple(item_ids),
    )


async def personal_assigned_ids(conn: aiomysql.Connection, circle_id: int, user_id: int) -> list[int]:
    rows = await fetch_all(
        conn,
        "SELECT id FROM items WHERE circle_id = %s AND assignee_id = %s AND status = 'assigned' "
        "AND source = 'personal' FOR UPDATE",
        (circle_id, user_id),
    )
    return [r["id"] for r in rows]


async def shared_assigned_ids(conn: aiomysql.Connection, circle_id: int, user_id: int) -> list[int]:
    rows = await fetch_all(
        conn,
        "SELECT id FROM items WHERE circle_id = %s AND assignee_id = %s AND status = 'assigned' "
        "AND source <> 'personal' FOR UPDATE",
        (circle_id, user_id),
    )
    return [r["id"] for r in rows]


async def delete_item(conn: aiomysql.Connection, item_id: int) -> int:
    return await execute(conn, "DELETE FROM items WHERE id = %s", (item_id,))


async def revert_purchased(conn: aiomysql.Connection, item_ids: list[int]) -> None:
    if not item_ids:
        return
    ids = placeholders(item_ids)
    await execute(
        conn,
        f"UPDATE items SET status = 'cancelled' WHERE id IN ({ids}) AND status = 'purchased' AND source = 'unplanned'",
        tuple(item_ids),
    )
    await execute(
        conn,
        f"UPDATE items SET status = 'open', source = 'request', assignee_id = NULL, assigned_at = NULL, "
        f"purchased_at = NULL WHERE id IN ({ids}) AND status = 'purchased'",
        tuple(item_ids),
    )


# --- suggestions («часто покупаете») -----------------------------------------


async def suggestions(
    conn: aiomysql.Connection, circle_id: int, viewer_id: int, query: str | None, limit: int
) -> list[dict[str, Any]]:
    """Titles used in this circle, most frequent first, with what was entered the last time.

    Other members' personal wishes stay private.
    """
    where = "circle_id = %s AND status <> 'cancelled' AND (source <> 'personal' OR created_by = %s)"
    params: list[Any] = [circle_id, viewer_id]
    if query:
        escaped = query.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
        where += " AND title LIKE %s"
        params.append(f"%{escaped}%")
    sql = f"""
        SELECT title, item_type, quantity, unit, category_id, price, unit_price, preferred_place, times, in_list
        FROM (
            SELECT title, item_type, quantity, unit, category_id, price, unit_price, preferred_place,
                   COUNT(*) OVER w AS times,
                   SUM(status IN ('open', 'assigned')) OVER w AS in_list,
                   ROW_NUMBER() OVER (PARTITION BY LOWER(title) ORDER BY id DESC) AS rn,
                   MAX(id) OVER w AS last_id
            FROM items WHERE {where}
            WINDOW w AS (PARTITION BY LOWER(title))
        ) t
        WHERE rn = 1
        ORDER BY {"LOWER(title) LIKE %s DESC, " if query else ""}times DESC, last_id DESC
        LIMIT %s
    """
    if query:
        params.append(query.lower().replace("%", "").replace("_", "") + "%")
    params.append(limit)
    return await fetch_all(conn, sql, tuple(params))


async def has_active_title(conn: aiomysql.Connection, circle_id: int, title: str) -> bool:
    row = await fetch_one(
        conn,
        "SELECT id FROM items WHERE circle_id = %s AND LOWER(title) = LOWER(%s) AND status IN ('open', 'assigned') "
        "LIMIT 1",
        (circle_id, title),
    )
    return row is not None


async def sync_stamp(conn: aiomysql.Connection, circle_id: int) -> str:
    row = await fetch_one(
        conn, "SELECT COUNT(*) AS n, MAX(updated_at) AS t FROM items WHERE circle_id = %s", (circle_id,)
    )
    return f"{row['n']}:{row['t']}" if row else ""


# --- repeating items -----------------------------------------------------------

RECURRING_COLUMNS = (
    "id, circle_id, created_by, title, item_type, quantity, unit, category_id, note, price, unit_price, "
    "preferred_place, personal, period, every_n, next_run_on, is_active, created_at"
)
RECURRING_FIELDS = {
    "title",
    "item_type",
    "quantity",
    "unit",
    "category_id",
    "note",
    "price",
    "unit_price",
    "preferred_place",
    "personal",
    "period",
    "every_n",
    "next_run_on",
    "is_active",
}


async def create_recurring(conn: aiomysql.Connection, data: dict[str, Any]) -> int:
    cols = list(data.keys())
    return await insert(
        conn,
        f"INSERT INTO recurring_items ({', '.join(cols)}) VALUES ({placeholders(cols)})",
        tuple(data[c] for c in cols),
    )


async def list_recurring(conn: aiomysql.Connection, circle_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT {RECURRING_COLUMNS} FROM recurring_items WHERE circle_id = %s ORDER BY is_active DESC, next_run_on",
        (circle_id,),
    )


async def get_recurring(
    conn: aiomysql.Connection, circle_id: int, rule_id: int, for_update: bool = False
) -> dict[str, Any] | None:
    sql = f"SELECT {RECURRING_COLUMNS} FROM recurring_items WHERE id = %s AND circle_id = %s"
    if for_update:
        sql += " FOR UPDATE"
    return await fetch_one(conn, sql, (rule_id, circle_id))


async def update_recurring(conn: aiomysql.Connection, rule_id: int, fields: dict[str, Any]) -> None:
    cols = [k for k in fields if k in RECURRING_FIELDS]
    if not cols:
        return
    assignments = ", ".join(f"{c} = %s" for c in cols)
    await execute(
        conn, f"UPDATE recurring_items SET {assignments} WHERE id = %s", (*[fields[c] for c in cols], rule_id)
    )


async def delete_recurring(conn: aiomysql.Connection, rule_id: int) -> None:
    await execute(conn, "DELETE FROM recurring_items WHERE id = %s", (rule_id,))


async def lease_due_recurring(conn: aiomysql.Connection, today: Any, limit: int) -> list[dict[str, Any]]:
    """Due rules of active circles, locked so that several workers never add the same item twice."""
    return await fetch_all(
        conn,
        f"SELECT {', '.join('r.' + c.strip() for c in RECURRING_COLUMNS.split(','))} "
        "FROM recurring_items r JOIN circles c ON c.id = r.circle_id "
        "JOIN circle_members cm ON cm.circle_id = r.circle_id AND cm.user_id = r.created_by "
        "WHERE r.is_active = TRUE AND r.next_run_on <= %s AND c.is_archived = FALSE "
        "ORDER BY r.next_run_on LIMIT %s FOR UPDATE OF r SKIP LOCKED",
        (today, limit),
    )


# --- «новые для вас» -----------------------------------------------------------


async def seen_at(conn: aiomysql.Connection, user_id: int, circle_id: int, for_update: bool = False) -> Any:
    """When the person last looked at the shared list (or joined the circle, if never)."""
    return await fetch_value(
        conn,
        "SELECT COALESCE(s.seen_at, cm.joined_at) FROM circle_members cm "
        "LEFT JOIN circle_seen s ON s.user_id = cm.user_id AND s.circle_id = cm.circle_id "
        "WHERE cm.user_id = %s AND cm.circle_id = %s" + (" FOR UPDATE" if for_update else ""),
        (user_id, circle_id),
    )


async def mark_seen(conn: aiomysql.Connection, user_id: int, circle_id: int, at: Any) -> None:
    await execute(
        conn,
        "INSERT INTO circle_seen (user_id, circle_id, seen_at) VALUES (%s, %s, %s) "
        "ON DUPLICATE KEY UPDATE seen_at = GREATEST(seen_at, VALUES(seen_at))",
        (user_id, circle_id, at),
    )
