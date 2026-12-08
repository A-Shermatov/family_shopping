import contextlib
import csv
import io
import uuid
from datetime import datetime, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any

import aiomysql
from fastapi import UploadFile

from app.core import events
from app.core.config import get_settings
from app.core.db import db
from app.core.errors import BadRequest, Conflict, Forbidden, NotFound
from app.core.security import to_naive_utc, utcnow
from app.modules.circles.deps import Membership
from app.modules.expenses import repository as repo
from app.modules.expenses.schemas import (
    CategoryTotal,
    CheckoutIn,
    CheckoutOut,
    ExpenseCreateIn,
    ExpenseLineOut,
    ExpenseOut,
    MemberTotal,
    PlaceTotal,
    ReportSummary,
    TypeSplit,
)
from app.modules.items import service as items_service
from app.modules.platform_admin.settings import get_setting
from app.modules.users import service as users_service

ZERO = Decimal("0.00")
EXPENSE_DELETE_WINDOW = timedelta(hours=24)

count_for_circle = repo.count_for_circle


# --- presentation ------------------------------------------------------------


async def _expenses_out(conn: aiomysql.Connection, viewer_id: int, rows: list[dict[str, Any]]) -> list[ExpenseOut]:
    lines = await repo.lines_for(conn, [r["id"] for r in rows])
    items = {i["id"]: i for i in await items_service.get_items_by_ids(conn, [ln["item_id"] for ln in lines])}
    categories = await items_service.categories_by_ids(
        conn, sorted({r["category_id"] for r in rows if r["category_id"]})
    )
    people = await users_service.people(conn, viewer_id, [r["paid_by_user_id"] for r in rows])
    by_expense: dict[int, list[ExpenseLineOut]] = {}
    for ln in lines:
        item = items.get(ln["item_id"])
        if item is None:
            continue
        by_expense.setdefault(ln["expense_id"], []).append(
            ExpenseLineOut(
                item_id=item["id"],
                title=item["title"],
                item_type=item["item_type"],
                source=item["source"],
                amount=ln["allocated_amount"],
            )
        )
    return [
        ExpenseOut(
            id=r["id"],
            amount=r["amount"],
            currency=r["currency"],
            title=r["title"],
            place=r["place"],
            category=items_service.category_out(categories[r["category_id"]])
            if r["category_id"] in categories
            else None,
            paid_by=people.get(r["paid_by_user_id"]),
            spent_at=r["spent_at"],
            note=r["note"],
            has_receipt=bool(r["receipt_path"]),
            lines=by_expense.get(r["id"], []),
            created_at=r["created_at"],
        )
        for r in rows
    ]


def _spent_at(value: datetime | None) -> datetime:
    if value is None:
        return utcnow()
    value = to_naive_utc(value)
    if value > utcnow() + timedelta(minutes=5):
        raise BadRequest("Дата покупки не может быть в будущем", code="spent_at_in_future")
    return value


# --- checkout ----------------------------------------------------------------


async def checkout(m: Membership, body: CheckoutIn) -> CheckoutOut:
    """Close a shopping trip in one transaction.

    1. Lock everything currently assigned to me in this circle (SELECT ... FOR UPDATE).
    2. Items I ticked become ``purchased`` and are linked to the new expense.
    3. Things bought without a request are created already purchased.
    4. Shared items I did not tick go back to the pool with ``carry_over_count + 1``.
       My personal wishes stay in my list.
    """
    spent_at = _spent_at(body.spent_at)
    async with db.transaction() as conn:
        await items_service.validate_category(conn, m.circle_id, body.category_id)

        mine = await items_service.lock_my_assigned(conn, m.circle_id, m.user_id)
        mine_by_id = {r["id"]: r for r in mine}
        missing = [p.item_id for p in body.purchased if p.item_id not in mine_by_id]
        if missing:
            raise Conflict(
                "Некоторые позиции не числятся за вами", code="items_not_assigned", details={"item_ids": missing}
            )

        lines: list[tuple[int, Decimal | None]] = [(p.item_id, p.price) for p in body.purchased]
        for extra in body.extra_items:
            data = extra.model_dump()
            data["purchased_at"] = spent_at
            item_id = await items_service.create_unplanned(conn, m.circle_id, m.user_id, data)
            lines.append((item_id, extra.price))

        priced_sum = sum((price for _, price in lines if price is not None), ZERO)
        amount = body.amount if body.amount is not None else priced_sum
        if amount <= 0:
            raise BadRequest("Укажите сумму по чеку или цены позиций", code="amount_required")

        expense_id = await repo.insert_expense(
            conn,
            {
                "circle_id": m.circle_id,
                "paid_by_user_id": m.user_id,
                "title": body.title,
                "amount": amount,
                "currency": m.currency,
                "category_id": body.category_id,
                "place": body.place,
                "spent_at": spent_at,
                "note": body.note,
            },
        )
        if lines:
            await repo.insert_lines(conn, expense_id, lines)
        if body.purchased:
            await items_service.mark_purchased(conn, [(p.item_id, p.price) for p in body.purchased], m.user_id)

        bought = {p.item_id for p in body.purchased}
        leftover = [r for r in mine if r["id"] not in bought]
        kept_personal = [r["id"] for r in leftover if r["source"] == "personal"]
        returned: list[int] = []
        if body.return_unpurchased:
            returned = [r["id"] for r in leftover if r["source"] != "personal"]
            await items_service.return_unbought(conn, returned)
        else:
            kept_personal = [r["id"] for r in leftover]

        await events.publish(
            conn,
            events.PURCHASE_COMPLETED,
            circle_id=m.circle_id,
            expense_id=expense_id,
            user_id=m.user_id,
            item_ids=[item_id for item_id, _ in lines],
            returned_ids=returned,
        )
        row = await repo.get_expense(conn, m.circle_id, expense_id)
        expense = (await _expenses_out(conn, m.user_id, [row]))[0]
    return CheckoutOut(expense=expense, returned_item_ids=returned, kept_personal_item_ids=kept_personal)


async def create_expense(m: Membership, body: ExpenseCreateIn) -> ExpenseOut:
    async with db.transaction() as conn:
        await items_service.validate_category(conn, m.circle_id, body.category_id)
        expense_id = await repo.insert_expense(
            conn,
            {
                "circle_id": m.circle_id,
                "paid_by_user_id": m.user_id,
                "title": body.title,
                "amount": body.amount,
                "currency": m.currency,
                "category_id": body.category_id,
                "place": body.place,
                "spent_at": _spent_at(body.spent_at),
                "note": body.note,
            },
        )
        row = await repo.get_expense(conn, m.circle_id, expense_id)
        return (await _expenses_out(conn, m.user_id, [row]))[0]


# --- reading -----------------------------------------------------------------


async def list_expenses(
    m: Membership, *, date_from: datetime | None, date_to: datetime | None, cursor: int | None, limit: int
) -> tuple[list[ExpenseOut], int | None]:
    async with db.connection() as conn:
        rows = await repo.list_expenses(
            conn,
            circle_id=m.circle_id,
            # Without report access a member sees only what they paid for.
            paid_by=None if m.can_view_reports else m.user_id,
            date_from=to_naive_utc(date_from) if date_from else None,
            date_to=to_naive_utc(date_to) if date_to else None,
            cursor=cursor,
            limit=limit + 1,
        )
        next_cursor = rows[limit - 1]["id"] if len(rows) > limit else None
        return await _expenses_out(conn, m.user_id, rows[:limit]), next_cursor


async def _visible_expense(conn: aiomysql.Connection, m: Membership, expense_id: int, for_update: bool = False) -> dict:
    row = await repo.get_expense(conn, m.circle_id, expense_id, for_update=for_update)
    if row is None or (row["paid_by_user_id"] != m.user_id and not m.can_view_reports):
        raise NotFound("Расход не найден", code="expense_not_found")
    return row


async def get_expense(m: Membership, expense_id: int) -> ExpenseOut:
    async with db.connection() as conn:
        row = await _visible_expense(conn, m, expense_id)
        return (await _expenses_out(conn, m.user_id, [row]))[0]


async def delete_expense(m: Membership, expense_id: int) -> None:
    """The payer may delete within 24 hours; the owner at any time. Items return to the list."""
    async with db.transaction() as conn:
        row = await _visible_expense(conn, m, expense_id, for_update=True)
        own_recent = row["paid_by_user_id"] == m.user_id and utcnow() - row["created_at"] <= EXPENSE_DELETE_WINDOW
        if not (own_recent or m.is_owner):
            raise Forbidden("Удалить расход может плательщик в течение суток или владелец", code="expense_locked")
        item_ids = [ln["item_id"] for ln in await repo.lines_for(conn, [expense_id])]
        await repo.delete_lines(conn, expense_id)
        await items_service.revert_purchase(conn, item_ids)
        await repo.soft_delete(conn, expense_id)


# --- receipts ----------------------------------------------------------------

_SIGNATURES = {
    "jpg": (b"\xff\xd8\xff",),
    "png": (b"\x89PNG\r\n\x1a\n",),
}


def _image_ext(head: bytes) -> str | None:
    for ext, sigs in _SIGNATURES.items():
        if any(head.startswith(s) for s in sigs):
            return ext
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "webp"
    if head[4:12] in (b"ftypheic", b"ftypheix", b"ftypmif1", b"ftyphevc"):
        return "heic"
    return None


async def upload_receipt(m: Membership, expense_id: int, file: UploadFile) -> ExpenseOut:
    settings = get_settings()
    async with db.connection() as conn:
        if not await get_setting(conn, "receipts_enabled"):
            raise Forbidden("Загрузка чеков отключена", code="receipts_disabled")
        row = await _visible_expense(conn, m, expense_id)
    if row["paid_by_user_id"] != m.user_id and not m.is_owner:
        raise Forbidden("Чек прикрепляет плательщик или владелец", code="receipt_forbidden")

    limit = settings.max_receipt_mb * 1024 * 1024
    data = await file.read(limit + 1)
    if len(data) > limit:
        raise BadRequest(f"Файл больше {settings.max_receipt_mb} МБ", code="receipt_too_large")
    ext = _image_ext(data[:16])
    if ext is None:
        raise BadRequest("Нужна фотография: JPEG, PNG, WEBP или HEIC", code="receipt_bad_type")

    relative = f"circle_{m.circle_id}/{uuid.uuid4().hex}.{ext}"
    target = Path(settings.receipts_dir) / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)

    old = row["receipt_path"]
    async with db.transaction() as conn:
        await repo.set_receipt(conn, expense_id, relative)
        row = await repo.get_expense(conn, m.circle_id, expense_id)
        result = (await _expenses_out(conn, m.user_id, [row]))[0]
    if old:
        _remove_receipt_file(old)
    return result


def receipt_file(relative: str) -> Path:
    base = Path(get_settings().receipts_dir).resolve()
    path = (base / relative).resolve()
    if base not in path.parents:
        raise NotFound("Чек не найден", code="receipt_not_found")
    return path


def _remove_receipt_file(relative: str) -> None:
    with contextlib.suppress(OSError, NotFound):
        receipt_file(relative).unlink(missing_ok=True)


async def get_receipt_path(m: Membership, expense_id: int) -> Path:
    async with db.connection() as conn:
        row = await _visible_expense(conn, m, expense_id)
    if not row["receipt_path"]:
        raise NotFound("Чек не прикреплён", code="receipt_not_found")
    path = receipt_file(row["receipt_path"])
    if not path.exists():
        raise NotFound("Чек не найден", code="receipt_not_found")
    return path


# --- reports -----------------------------------------------------------------


def _period(date_from: datetime | None, date_to: datetime | None) -> tuple[datetime, datetime]:
    dto = to_naive_utc(date_to) if date_to else utcnow() + timedelta(seconds=1)
    dfrom = to_naive_utc(date_from) if date_from else dto - timedelta(days=30)
    if dfrom >= dto:
        raise BadRequest("Начало периода должно быть раньше конца", code="period_invalid")
    if dto - dfrom > timedelta(days=366 * 3):
        raise BadRequest("Период не больше трёх лет", code="period_too_long")
    return dfrom, dto


async def report_summary(m: Membership, date_from: datetime | None, date_to: datetime | None) -> ReportSummary:
    dfrom, dto = _period(date_from, date_to)
    async with db.connection() as conn:
        totals = await repo.report_totals(conn, m.circle_id, dfrom, dto)
        by_category = await repo.report_by_category(conn, m.circle_id, dfrom, dto)
        by_member = await repo.report_by_member(conn, m.circle_id, dfrom, dto)
        by_place = await repo.report_by_place(conn, m.circle_id, dfrom, dto)
        allocated = await repo.report_allocated_by_type(conn, m.circle_id, dfrom, dto)
        unallocated = await repo.report_unallocated_by_type(conn, m.circle_id, dfrom, dto)
        people = await users_service.people(conn, m.user_id, [r["user_id"] for r in by_member])

    split = {"product": ZERO, "service": ZERO, "unspecified": ZERO}
    for r in allocated:
        split[r["item_type"]] += Decimal(r["total"] or 0)
    for r in unallocated:
        key = r["item_type"] if r["item_type"] in ("product", "service") else "unspecified"
        split[key] += Decimal(r["total"] or 0)

    return ReportSummary(
        date_from=dfrom,
        date_to=dto,
        currency=m.currency,
        total=Decimal(totals["total"] or 0),
        count=int(totals["count"] or 0),
        by_type=TypeSplit(**split),
        by_category=[
            CategoryTotal(
                category_id=r["category_id"],
                name=r["name"] or "Без категории",
                color=r["color"],
                total=r["total"],
                count=r["count"],
            )
            for r in by_category
        ],
        by_member=[MemberTotal(user=people.get(r["user_id"]), total=r["total"], count=r["count"]) for r in by_member],
        by_place=[PlaceTotal(place=r["place"] or "Не указано", total=r["total"], count=r["count"]) for r in by_place],
    )


async def export_csv(m: Membership, date_from: datetime | None, date_to: datetime | None) -> str:
    dfrom, dto = _period(date_from, date_to)
    async with db.connection() as conn:
        if not await get_setting(conn, "export_enabled"):
            raise Forbidden("Экспорт отключён", code="export_disabled")
        rows = await repo.export_rows(conn, m.circle_id, dfrom, dto)
        people = await users_service.people(conn, m.user_id, [r["paid_by_user_id"] for r in rows])

    buffer = io.StringIO()
    buffer.write("﻿")  # BOM so Excel opens Cyrillic correctly
    writer = csv.writer(buffer, delimiter=";")
    writer.writerow(["Дата", "Название", "Сумма", "Валюта", "Категория", "Где", "Кто платил", "Позиции", "Комментарий"])
    for r in rows:
        writer.writerow(
            [
                r["spent_at"].strftime("%Y-%m-%d %H:%M"),
                _csv_safe(r["title"]),
                format(r["amount"], "f").replace(".", ","),
                r["currency"],
                _csv_safe(r["category"]),
                _csv_safe(r["place"]),
                _csv_safe(people[r["paid_by_user_id"]].display_name if r["paid_by_user_id"] in people else ""),
                _csv_safe(r["items"]),
                _csv_safe(r["note"]),
            ]
        )
    return buffer.getvalue()


def _csv_safe(value: str | None) -> str:
    """Neutralise spreadsheet formula injection (=, +, -, @ at the start of a cell)."""
    if not value:
        return ""
    return "'" + value if value[0] in "=+-@\t\r" else value


# --- platform admin ----------------------------------------------------------


async def admin_delete_expense(conn: aiomysql.Connection, expense_id: int) -> None:
    row = await repo.get_expense_any(conn, expense_id)
    if row is None or row["is_deleted"]:
        raise NotFound("Расход не найден", code="expense_not_found")
    item_ids = [ln["item_id"] for ln in await repo.lines_for(conn, [expense_id])]
    await repo.delete_lines(conn, expense_id)
    await items_service.revert_purchase(conn, item_ids)
    await repo.admin_soft_delete(conn, expense_id)


async def admin_delete_receipt(conn: aiomysql.Connection, expense_id: int) -> None:
    row = await repo.get_expense_any(conn, expense_id)
    if row is None or not row["receipt_path"]:
        raise NotFound("Чек не найден", code="receipt_not_found")
    await repo.set_receipt(conn, expense_id, None)
    _remove_receipt_file(row["receipt_path"])
