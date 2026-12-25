"""«Моё»: money coming in and what is left.

Only the personal circle has incomes. The balance subtracts everything I spent:
«Моё» plus my part of the family circles, the same total as «Потрачено в этом месяце».
The balance starts at the first income, so expenses recorded before the user
began tracking incomes don't make it negative.
"""

from datetime import datetime, timedelta
from decimal import Decimal
from typing import Any

import aiomysql

from app.core import localtime
from app.core.db import db
from app.core.errors import BadRequest, Conflict, NotFound
from app.core.security import to_naive_utc, utcnow
from app.modules.circles import service as circles_service
from app.modules.circles.deps import Membership
from app.modules.expenses import service as expenses_service
from app.modules.incomes import repository as repo
from app.modules.incomes.schemas import (
    BalanceOut,
    IncomeCreateIn,
    IncomeOut,
    IncomeSourceIn,
    IncomeSourceOut,
    IncomeSourceTotal,
)

CENT = Decimal("0.01")

# Created the first time «Моё» asks for its sources; the user adds more on the spot.
STARTER_SOURCES: list[tuple[str, str | None]] = [
    ("Зарплата", "salary"),
    ("Подарок", "gift"),
    ("Долг", "debt"),
    ("Другое", "wallet"),
]


def _personal_only(m: Membership) -> None:
    if not m.is_personal:
        raise Conflict("Приход записывается только в «Моё»", code="personal_only")


def _source_out(r: dict[str, Any]) -> IncomeSourceOut:
    return IncomeSourceOut(id=r["id"], name=r["name"], icon=r["icon"], sort_order=r["sort_order"])


def _received_at(value: datetime | None) -> datetime:
    if value is None:
        return utcnow()
    value = to_naive_utc(value)
    if value > utcnow() + timedelta(minutes=5):
        raise BadRequest("Дата прихода не может быть в будущем", code="received_at_in_future")
    return value


# --- sources -----------------------------------------------------------------


async def _ensure_starters(conn: aiomysql.Connection, circle_id: int) -> None:
    # Lock before the first plain read: two first requests must not both add them.
    await circles_service.lock_circle(conn, circle_id)
    if await repo.count_sources(conn, circle_id) == 0:
        await repo.insert_sources(conn, circle_id, STARTER_SOURCES)


async def list_sources(m: Membership) -> list[IncomeSourceOut]:
    _personal_only(m)
    async with db.transaction() as conn:
        await _ensure_starters(conn, m.circle_id)
        return [_source_out(r) for r in await repo.list_sources(conn, m.circle_id)]


async def create_source(m: Membership, body: IncomeSourceIn) -> IncomeSourceOut:
    _personal_only(m)
    async with db.transaction() as conn:
        await _ensure_starters(conn, m.circle_id)
        source_id = await repo.insert_source(
            conn,
            {
                "circle_id": m.circle_id,
                "name": body.name.strip(),
                "icon": body.icon,
                "sort_order": await repo.next_source_order(conn, m.circle_id),
            },
        )
        return _source_out(await repo.get_source(conn, m.circle_id, source_id))


async def _source(conn: aiomysql.Connection, m: Membership, source_id: int) -> dict[str, Any]:
    row = await repo.get_source(conn, m.circle_id, source_id)
    if row is None or row["is_archived"]:
        raise NotFound("Источник не найден", code="income_source_not_found")
    return row


async def update_source(m: Membership, source_id: int, fields: dict[str, Any]) -> IncomeSourceOut:
    _personal_only(m)
    if fields.get("name") is not None:
        fields["name"] = fields["name"].strip()
    async with db.transaction() as conn:
        await _source(conn, m, source_id)
        await repo.update_source(conn, source_id, fields)
        return _source_out(await repo.get_source(conn, m.circle_id, source_id))


async def archive_source(m: Membership, source_id: int) -> None:
    """Hidden from the picker; incomes already recorded keep showing its name."""
    _personal_only(m)
    async with db.transaction() as conn:
        await _source(conn, m, source_id)
        await repo.update_source(conn, source_id, {"is_archived": True})


# --- incomes -----------------------------------------------------------------


async def _incomes_out(conn: aiomysql.Connection, rows: list[dict[str, Any]]) -> list[IncomeOut]:
    sources = await repo.sources_by_ids(conn, sorted({r["source_id"] for r in rows if r["source_id"]}))
    return [
        IncomeOut(
            id=r["id"],
            amount=r["amount"],
            currency=r["currency"],
            title=r["title"],
            source=_source_out(sources[r["source_id"]]) if r["source_id"] in sources else None,
            received_at=r["received_at"],
            note=r["note"],
            created_at=r["created_at"],
        )
        for r in rows
    ]


async def create_income(m: Membership, body: IncomeCreateIn) -> IncomeOut:
    _personal_only(m)
    async with db.transaction() as conn:
        if body.source_id is not None:
            await _source(conn, m, body.source_id)
        income_id = await repo.insert_income(
            conn,
            {
                "circle_id": m.circle_id,
                "user_id": m.user_id,
                "source_id": body.source_id,
                "amount": body.amount,
                "currency": m.currency,
                "title": (body.title or "").strip() or None,
                "received_at": _received_at(body.received_at),
                "note": body.note,
            },
        )
        return (await _incomes_out(conn, [await repo.get_income(conn, m.circle_id, income_id)]))[0]


async def list_incomes(
    m: Membership, *, date_from: datetime | None, date_to: datetime | None, cursor: int | None, limit: int
) -> tuple[list[IncomeOut], int | None]:
    _personal_only(m)
    async with db.connection() as conn:
        rows = await repo.list_incomes(
            conn,
            circle_id=m.circle_id,
            date_from=to_naive_utc(date_from) if date_from else None,
            date_to=to_naive_utc(date_to) if date_to else None,
            cursor=cursor,
            limit=limit + 1,
        )
        next_cursor = rows[limit - 1]["id"] if len(rows) > limit else None
        return await _incomes_out(conn, rows[:limit]), next_cursor


async def delete_income(m: Membership, income_id: int) -> None:
    _personal_only(m)
    async with db.transaction() as conn:
        if await repo.get_income(conn, m.circle_id, income_id) is None:
            raise NotFound("Приход не найден", code="income_not_found")
        await repo.delete_income(conn, income_id)


# --- balance -----------------------------------------------------------------


async def balance(m: Membership, month: str | None) -> BalanceOut:
    """Остаток = all incomes − everything I spent since the first income; plus this month's in and out.

    «Everything I spent» is the same total as «Потрачено в этом месяце»: «Моё» itself plus my part
    of the family circles («Моё в семье»).
    """
    _personal_only(m)
    today = localtime.today()
    year, mon = (int(month[:4]), int(month[5:7])) if month else (today.year, today.month)
    start, end = localtime.month_bounds_of(year, mon)

    async def spent(conn: aiomysql.Connection, dfrom: datetime, dto: datetime) -> Decimal:
        own = await expenses_service.spent_between(conn, m.circle_id, dfrom, dto)
        return own + await expenses_service.my_family_spent_between(conn, m.user_id, dfrom, dto)

    async with db.connection() as conn:
        first_at, total_in = await repo.first_and_total(conn, m.circle_id)
        spent_since = await spent(conn, first_at, utcnow() + timedelta(days=1)) if first_at is not None else Decimal(0)
        month_spent = await spent(conn, start, end)
        by_source = await repo.totals_by_source(conn, m.circle_id, start, end)
        sources = await repo.sources_by_ids(conn, [r["source_id"] for r in by_source if r["source_id"]])

    totals = [
        IncomeSourceTotal(
            source_id=r["source_id"],
            name=sources[r["source_id"]]["name"] if r["source_id"] in sources else "Без источника",
            icon=sources[r["source_id"]]["icon"] if r["source_id"] in sources else None,
            amount=Decimal(r["amount"]).quantize(CENT),
        )
        for r in by_source
    ]
    totals.sort(key=lambda t: t.amount, reverse=True)
    return BalanceOut(
        currency=m.currency,
        balance=(total_in - spent_since).quantize(CENT),
        since=first_at,
        month=f"{year:04d}-{mon:02d}",
        month_income=sum((t.amount for t in totals), Decimal(0)).quantize(CENT),
        month_spent=month_spent.quantize(CENT),
        month_sources=totals,
    )


sync_stamp = repo.sync_stamp
