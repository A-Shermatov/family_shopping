from datetime import datetime
from decimal import Decimal
from typing import Any

import aiomysql

from app.core.db import execute, execute_many, fetch_all, fetch_one, fetch_value, insert, placeholders

EXPENSE_COLUMNS = (
    "id, circle_id, paid_by_user_id, title, amount, currency, category_id, place, receipt_path, spent_at, note, "
    "is_shared, shared_amount, is_deleted, created_at"
)


async def insert_expense(conn: aiomysql.Connection, data: dict[str, Any]) -> int:
    cols = list(data.keys())
    return await insert(
        conn, f"INSERT INTO expenses ({', '.join(cols)}) VALUES ({placeholders(cols)})", tuple(data[c] for c in cols)
    )


async def insert_lines(
    conn: aiomysql.Connection, expense_id: int, lines: list[tuple[int, Decimal | None, bool]]
) -> None:
    await execute_many(
        conn,
        "INSERT INTO expense_items (expense_id, item_id, allocated_amount, is_shared) VALUES (%s, %s, %s, %s)",
        [(expense_id, item_id, amount, shared) for item_id, amount, shared in lines],
    )


async def get_expense(
    conn: aiomysql.Connection, circle_id: int, expense_id: int, for_update: bool = False
) -> dict[str, Any] | None:
    sql = f"SELECT {EXPENSE_COLUMNS} FROM expenses WHERE id = %s AND circle_id = %s AND is_deleted = FALSE"
    if for_update:
        sql += " FOR UPDATE"
    return await fetch_one(conn, sql, (expense_id, circle_id))


async def get_expense_any(conn: aiomysql.Connection, expense_id: int) -> dict[str, Any] | None:
    return await fetch_one(conn, f"SELECT {EXPENSE_COLUMNS} FROM expenses WHERE id = %s", (expense_id,))


async def list_expenses(
    conn: aiomysql.Connection,
    *,
    circle_id: int,
    paid_by: int | None,
    date_from: datetime | None,
    date_to: datetime | None,
    cursor: int | None,
    limit: int,
) -> list[dict[str, Any]]:
    where = ["circle_id = %s", "is_deleted = FALSE"]
    params: list[Any] = [circle_id]
    if paid_by is not None:
        where.append("paid_by_user_id = %s")
        params.append(paid_by)
    if date_from is not None:
        where.append("spent_at >= %s")
        params.append(date_from)
    if date_to is not None:
        where.append("spent_at < %s")
        params.append(date_to)
    if cursor is not None:
        # Newest operation first; the cursor is the id of the last row seen, so ties on the
        # timestamp are broken by id. A row deleted since then only knows its id.
        at = await fetch_one(conn, "SELECT spent_at FROM expenses WHERE id = %s", (cursor,))
        if at is None:
            where.append("id < %s")
            params.append(cursor)
        else:
            where.append("(spent_at < %s OR (spent_at = %s AND id < %s))")
            params.extend([at["spent_at"], at["spent_at"], cursor])
    return await fetch_all(
        conn,
        f"SELECT {EXPENSE_COLUMNS} FROM expenses WHERE {' AND '.join(where)} ORDER BY spent_at DESC, id DESC LIMIT %s",
        (*params, limit),
    )


async def lines_for(conn: aiomysql.Connection, expense_ids: list[int]) -> list[dict[str, Any]]:
    if not expense_ids:
        return []
    return await fetch_all(
        conn,
        f"SELECT expense_id, item_id, allocated_amount, is_shared FROM expense_items "
        f"WHERE expense_id IN ({placeholders(expense_ids)}) ORDER BY item_id",
        tuple(expense_ids),
    )


async def delete_lines(conn: aiomysql.Connection, expense_id: int) -> None:
    await execute(conn, "DELETE FROM expense_items WHERE expense_id = %s", (expense_id,))


async def set_receipt(conn: aiomysql.Connection, expense_id: int, path: str | None) -> None:
    await execute(conn, "UPDATE expenses SET receipt_path = %s WHERE id = %s", (path, expense_id))


async def soft_delete(conn: aiomysql.Connection, expense_id: int) -> None:
    await execute(conn, "UPDATE expenses SET is_deleted = TRUE WHERE id = %s", (expense_id,))


async def count_for_circle(conn: aiomysql.Connection, circle_id: int) -> int:
    value = await fetch_value(
        conn, "SELECT COUNT(*) FROM expenses WHERE circle_id = %s AND is_deleted = FALSE", (circle_id,)
    )
    return int(value or 0)


# --- reports (read model) -----------------------------------------------------
# Reports are read-only analytics. They are the one documented place where the
# expenses module reads the items and categories tables directly (joins), because
# aggregating through service calls would be both slow and pointless.

PERIOD = "e.circle_id = %s AND e.is_deleted = FALSE AND e.spent_at >= %s AND e.spent_at < %s"


async def report_totals(conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime) -> dict[str, Any]:
    return await fetch_one(
        conn,
        f"SELECT COUNT(*) AS count, COALESCE(SUM(e.amount), 0) AS total FROM expenses e WHERE {PERIOD}",
        (circle_id, dfrom, dto),
    )


async def report_expense_rows(
    conn: aiomysql.Connection,
    circle_id: int,
    dfrom: datetime,
    dto: datetime,
    *,
    paid_by: int | None = None,
    limit: int | None = None,
) -> list[dict[str, Any]]:
    """Expenses of the period, newest first («что купили», траты по категориям)."""
    sql = (
        f"SELECT e.id, e.title, e.amount, e.category_id, e.paid_by_user_id, e.spent_at, e.place, e.is_shared "
        f"FROM expenses e WHERE {PERIOD}"
    )
    params: list[Any] = [circle_id, dfrom, dto]
    if paid_by is not None:
        sql += " AND e.paid_by_user_id = %s"
        params.append(paid_by)
    sql += " ORDER BY e.spent_at DESC, e.id DESC"
    if limit is not None:
        sql += " LIMIT %s"
        params.append(limit)
    return await fetch_all(conn, sql, tuple(params))


async def report_line_rows(conn: aiomysql.Connection, expense_ids: list[int]) -> list[dict[str, Any]]:
    """The bought items of these expenses with what was bought (quantity, unit, prices, category)."""
    if not expense_ids:
        return []
    return await fetch_all(
        conn,
        f"SELECT ei.expense_id, ei.allocated_amount, ei.is_shared, i.id AS item_id, i.title, i.item_type, "
        f"i.source, i.quantity, i.unit, i.unit_price, i.category_id "
        f"FROM expense_items ei JOIN items i ON i.id = ei.item_id "
        f"WHERE ei.expense_id IN ({placeholders(expense_ids)}) ORDER BY ei.expense_id, i.id",
        tuple(expense_ids),
    )


async def report_by_member(
    conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime
) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT e.paid_by_user_id AS user_id, COUNT(*) AS count, SUM(e.amount) AS total "
        f"FROM expenses e WHERE {PERIOD} GROUP BY e.paid_by_user_id ORDER BY total DESC",
        (circle_id, dfrom, dto),
    )


async def report_by_place(
    conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime
) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT e.place, COUNT(*) AS count, SUM(e.amount) AS total "
        f"FROM expenses e WHERE {PERIOD} GROUP BY e.place ORDER BY total DESC LIMIT 20",
        (circle_id, dfrom, dto),
    )


async def report_allocated_by_type(
    conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime
) -> list[dict[str, Any]]:
    """Money attributed to goods vs services through priced purchase lines."""
    return await fetch_all(
        conn,
        f"SELECT i.item_type, SUM(ei.allocated_amount) AS total "
        f"FROM expenses e JOIN expense_items ei ON ei.expense_id = e.id JOIN items i ON i.id = ei.item_id "
        f"WHERE {PERIOD} AND ei.allocated_amount IS NOT NULL GROUP BY i.item_type",
        (circle_id, dfrom, dto),
    )


async def report_unallocated_by_type(
    conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime
) -> list[dict[str, Any]]:
    """The rest of each expense (not covered by priced lines), classified by the expense category."""
    return await fetch_all(
        conn,
        f"SELECT c.item_type, SUM(GREATEST(e.amount - COALESCE(a.allocated, 0), 0)) AS total "
        f"FROM expenses e "
        f"LEFT JOIN (SELECT expense_id, SUM(allocated_amount) AS allocated FROM expense_items "
        f"           GROUP BY expense_id) a ON a.expense_id = e.id "
        f"LEFT JOIN categories c ON c.id = e.category_id "
        f"WHERE {PERIOD} GROUP BY c.item_type",
        (circle_id, dfrom, dto),
    )


async def export_rows(
    conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime
) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT e.id, e.spent_at, e.title, e.amount, e.currency, e.place, e.paid_by_user_id, e.note, "
        f"c.name AS category, "
        f"(SELECT GROUP_CONCAT(i.title ORDER BY i.id SEPARATOR '; ') FROM expense_items ei "
        f" JOIN items i ON i.id = ei.item_id WHERE ei.expense_id = e.id) AS items "
        f"FROM expenses e LEFT JOIN categories c ON c.id = e.category_id WHERE {PERIOD} ORDER BY e.spent_at",
        (circle_id, dfrom, dto),
    )


# --- platform admin ----------------------------------------------------------


async def admin_soft_delete(conn: aiomysql.Connection, expense_id: int) -> int:
    return await execute(
        conn, "UPDATE expenses SET is_deleted = TRUE WHERE id = %s AND is_deleted = FALSE", (expense_id,)
    )


# --- budget, balances, settlements ---------------------------------------------


async def spent_between(conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime) -> Decimal:
    value = await fetch_value(
        conn,
        "SELECT COALESCE(SUM(amount), 0) FROM expenses "
        "WHERE circle_id = %s AND is_deleted = FALSE AND spent_at >= %s AND spent_at < %s",
        (circle_id, dfrom, dto),
    )
    return Decimal(value or 0)


async def shared_expenses(conn: aiomysql.Connection, circle_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT paid_by_user_id, shared_amount AS amount, spent_at FROM expenses "
        "WHERE circle_id = %s AND is_deleted = FALSE AND shared_amount > 0",
        (circle_id,),
    )


SETTLEMENT_COLUMNS = "id, circle_id, from_user_id, to_user_id, amount, note, created_by, created_at"


async def insert_settlement(conn: aiomysql.Connection, data: dict[str, Any]) -> int:
    cols = list(data.keys())
    return await insert(
        conn,
        f"INSERT INTO settlements ({', '.join(cols)}) VALUES ({placeholders(cols)})",
        tuple(data[c] for c in cols),
    )


async def list_settlements(conn: aiomysql.Connection, circle_id: int, limit: int | None = None) -> list[dict[str, Any]]:
    sql = f"SELECT {SETTLEMENT_COLUMNS} FROM settlements WHERE circle_id = %s AND is_deleted = FALSE ORDER BY id DESC"
    params: tuple[Any, ...] = (circle_id,)
    if limit is not None:
        sql += " LIMIT %s"
        params = (circle_id, limit)
    return await fetch_all(conn, sql, params)


async def get_settlement(conn: aiomysql.Connection, circle_id: int, settlement_id: int) -> dict[str, Any] | None:
    return await fetch_one(
        conn,
        f"SELECT {SETTLEMENT_COLUMNS} FROM settlements "
        "WHERE id = %s AND circle_id = %s AND is_deleted = FALSE FOR UPDATE",
        (settlement_id, circle_id),
    )


async def delete_settlement(conn: aiomysql.Connection, settlement_id: int) -> None:
    await execute(conn, "UPDATE settlements SET is_deleted = TRUE WHERE id = %s", (settlement_id,))


async def sync_stamp(conn: aiomysql.Connection, circle_id: int) -> str:
    row = await fetch_one(
        conn,
        "SELECT (SELECT CONCAT(COUNT(*), ':', COALESCE(MAX(id), 0), ':', SUM(is_deleted)) FROM expenses "
        "        WHERE circle_id = %s) AS e, "
        "       (SELECT CONCAT(COUNT(*), ':', COALESCE(MAX(id), 0), ':', SUM(is_deleted)) FROM settlements "
        "        WHERE circle_id = %s) AS s",
        (circle_id, circle_id),
    )
    return f"{row['e'] if row else ''}|{row['s'] if row else ''}"


async def expenses_between(
    conn: aiomysql.Connection, circle_id: int, dfrom: datetime, dto: datetime
) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        "SELECT paid_by_user_id, amount, shared_amount, spent_at, category_id FROM expenses "
        "WHERE circle_id = %s AND is_deleted = FALSE AND spent_at >= %s AND spent_at < %s",
        (circle_id, dfrom, dto),
    )


async def category_spent_between(
    conn: aiomysql.Connection, category_id: int, dfrom: datetime, dto: datetime
) -> Decimal:
    value = await fetch_value(
        conn,
        "SELECT COALESCE(SUM(amount), 0) FROM expenses "
        "WHERE category_id = %s AND is_deleted = FALSE AND spent_at >= %s AND spent_at < %s",
        (category_id, dfrom, dto),
    )
    return Decimal(value or 0)


QUICK_COLUMNS = "id, circle_id, user_id, title, category_id, amount, sort_order"


async def list_quick_buttons(conn: aiomysql.Connection, circle_id: int, user_id: int) -> list[dict[str, Any]]:
    return await fetch_all(
        conn,
        f"SELECT {QUICK_COLUMNS} FROM quick_buttons WHERE circle_id = %s AND user_id = %s ORDER BY sort_order, id",
        (circle_id, user_id),
    )


async def get_quick_button(
    conn: aiomysql.Connection, circle_id: int, user_id: int, button_id: int
) -> dict[str, Any] | None:
    return await fetch_one(
        conn,
        f"SELECT {QUICK_COLUMNS} FROM quick_buttons WHERE id = %s AND circle_id = %s AND user_id = %s",
        (button_id, circle_id, user_id),
    )


async def insert_quick_button(conn: aiomysql.Connection, data: dict[str, Any]) -> int:
    cols = list(data.keys())
    return await insert(
        conn,
        f"INSERT INTO quick_buttons ({', '.join(cols)}) VALUES ({placeholders(cols)})",
        tuple(data[c] for c in cols),
    )


async def update_quick_button(conn: aiomysql.Connection, button_id: int, fields: dict[str, Any]) -> None:
    cols = [k for k in fields if k in {"title", "amount", "category_id", "sort_order"}]
    if not cols:
        return
    assignments = ", ".join(f"{c} = %s" for c in cols)
    await execute(
        conn, f"UPDATE quick_buttons SET {assignments} WHERE id = %s", (*[fields[c] for c in cols], button_id)
    )


async def delete_quick_button(conn: aiomysql.Connection, button_id: int) -> None:
    await execute(conn, "DELETE FROM quick_buttons WHERE id = %s", (button_id,))
