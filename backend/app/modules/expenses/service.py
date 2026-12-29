import contextlib
import csv
import io
import shutil
import uuid
from datetime import datetime, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any

import aiomysql
from fastapi import UploadFile

from app.core import events, localtime
from app.core.config import get_settings
from app.core.db import db
from app.core.errors import BadRequest, Conflict, Forbidden, NotFound
from app.core.localtime import month_bounds
from app.core.security import to_naive_utc, utcnow
from app.modules.auth.deps import CurrentUser
from app.modules.circles import service as circles_service
from app.modules.circles.deps import Membership, circle_member
from app.modules.expenses import repository as repo
from app.modules.expenses.schemas import (
    BalanceOut,
    BalancesOut,
    BudgetOut,
    CategoryTotal,
    CheckoutIn,
    CheckoutOut,
    ExpenseCreateIn,
    ExpenseLineOut,
    ExpenseOut,
    ExtraItemIn,
    MemberTotal,
    MultiCheckoutIn,
    MultiCheckoutOut,
    PlaceTotal,
    PurchasedItemIn,
    PurchaseRowOut,
    PurchasesOut,
    QuickButtonIn,
    QuickButtonOut,
    QuickUseIn,
    ReportSummary,
    SettlementIn,
    SettlementOut,
    SpendingCategoryOut,
    SpendingCircleOut,
    SpendingDayOut,
    SpendingOut,
    TransferOut,
    TypeSplit,
)
from app.modules.items import service as items_service
from app.modules.platform_admin.settings import get_setting
from app.modules.users import service as users_service

ZERO = Decimal("0.00")
EXPENSE_DELETE_WINDOW = timedelta(hours=24)

count_for_circle = repo.count_for_circle
# Public for «Моё» balance (incomes module): sum of not-deleted expenses in [dfrom, dto).
spent_between = repo.spent_between


# --- presentation ------------------------------------------------------------


async def _expenses_out(conn: aiomysql.Connection, viewer_id: int, rows: list[dict[str, Any]]) -> list[ExpenseOut]:
    lines = await repo.lines_for(conn, [r["id"] for r in rows])
    items = {i["id"]: i for i in await items_service.get_items_by_ids(conn, [ln["item_id"] for ln in lines])}
    categories = await items_service.categories_by_ids(
        conn,
        sorted(
            {r["category_id"] for r in rows if r["category_id"]}
            | {i["category_id"] for i in items.values() if i["category_id"]}
        ),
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
                shared=bool(ln["is_shared"]),
                quantity=item["quantity"],
                unit=item["unit"],
                unit_price=item["unit_price"],
                category=items_service.category_out(categories[item["category_id"]])
                if item["category_id"] in categories
                else None,
            )
        )
    return [
        ExpenseOut(
            id=r["id"],
            circle_id=r["circle_id"],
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
            is_shared=bool(r["is_shared"]),
            shared_amount=r["shared_amount"],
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


def _shared_part(amount: Decimal, lines: list[tuple[int, Decimal | None, bool]], shared: bool) -> Decimal:
    """How much of the receipt is split in the circle.

    All lines shared → the whole receipt; none → 0; a mix → the prices of the shared lines.
    """
    if not lines:
        return amount if shared else ZERO
    flags = [s for _, _, s in lines]
    if all(flags):
        return amount
    if not any(flags):
        return ZERO
    return min(amount, sum((p for _, p, s in lines if s and p is not None), ZERO))


async def checkout(m: Membership, body: CheckoutIn) -> CheckoutOut:
    """Close a shopping trip in one circle, in one transaction (see ``_checkout_circle``)."""
    spent_at = _spent_at(body.spent_at)
    async with db.transaction() as conn:
        expense_id, returned, kept = await _checkout_circle(
            conn,
            m,
            purchased=body.purchased,
            extra_items=body.extra_items,
            amount=body.amount,
            category_id=body.category_id,
            shared=body.shared,
            spent_at=spent_at,
            place=body.place,
            title=body.title,
            note=body.note,
            return_unpurchased=body.return_unpurchased,
        )
        row = await repo.get_expense(conn, m.circle_id, expense_id)  # never None: allow_empty is off
        expense = (await _expenses_out(conn, m.user_id, [row]))[0]
    return CheckoutOut(expense=expense, returned_item_ids=returned, kept_personal_item_ids=kept)


async def checkout_many(user: CurrentUser, body: MultiCheckoutIn) -> MultiCheckoutOut:
    """«Мой список» from several circles: one trip, one expense per circle that bought something.

    Every group is checked out as in ``checkout``; a group with nothing bought only returns
    its unticked shared items. All circles change in one transaction.
    """
    spent_at = _spent_at(body.spent_at)
    groups = sorted(body.groups, key=lambda g: g.circle_id)  # same lock order for everyone
    memberships = []
    for g in groups:
        m = await circle_member(g.circle_id, user)
        if m.is_personal:
            raise BadRequest("В «Моё» нет списков покупок", code="personal_circle_checkout")
        memberships.append(m)

    created: list[tuple[Membership, int]] = []
    returned: list[int] = []
    kept: list[int] = []
    async with db.transaction() as conn:
        for m, g in zip(memberships, groups, strict=True):
            expense_id, back, stay = await _checkout_circle(
                conn,
                m,
                purchased=g.purchased,
                extra_items=g.extra_items,
                amount=g.amount,
                category_id=g.category_id,
                shared=g.shared,
                spent_at=spent_at,
                place=body.place,
                title=body.title,
                note=body.note,
                return_unpurchased=body.return_unpurchased,
                allow_empty=True,
            )
            if expense_id is not None:
                created.append((m, expense_id))
            returned += back
            kept += stay
        if not created:
            raise BadRequest("Отметьте покупки или укажите сумму", code="nothing_bought")
        expenses = [
            (await _expenses_out(conn, m.user_id, [await repo.get_expense(conn, m.circle_id, expense_id)]))[0]
            for m, expense_id in created
        ]
    return MultiCheckoutOut(expenses=expenses, returned_item_ids=returned, kept_personal_item_ids=kept)


async def _checkout_circle(
    conn: aiomysql.Connection,
    m: Membership,
    *,
    purchased: list[PurchasedItemIn],
    extra_items: list[ExtraItemIn],
    amount: Decimal | None,
    category_id: int | None,
    shared: bool,
    spent_at: datetime,
    place: str | None,
    title: str | None,
    note: str | None,
    return_unpurchased: bool,
    allow_empty: bool = False,
) -> tuple[int | None, list[int], list[int]]:
    """Close a shopping trip in one circle.

    1. Lock everything currently assigned to me in this circle (SELECT ... FOR UPDATE).
    2. Items I ticked become ``purchased`` and are linked to the new expense.
    3. Things bought without a request are created already purchased.
    4. Shared items I did not tick go back to the pool with ``carry_over_count + 1``.
       My personal wishes stay in my list.

    With ``allow_empty`` and nothing bought, no expense is made (only step 4): returns ``None``.
    """
    await items_service.validate_category(conn, m.circle_id, category_id)

    mine = await items_service.lock_my_assigned(conn, m.circle_id, m.user_id)
    mine_by_id = {r["id"]: r for r in mine}
    missing = [p.item_id for p in purchased if p.item_id not in mine_by_id]
    if missing:
        raise Conflict(
            "Некоторые позиции не числятся за вами", code="items_not_assigned", details={"item_ids": missing}
        )

    def share_line(explicit: bool | None, personal: bool) -> bool:
        # Nothing is split with «shared: false»; otherwise everything but my own wishes, unless chosen per line.
        if not shared:
            return False
        return explicit if explicit is not None else not personal

    expense_id: int | None = None
    lines: list[tuple[int, Decimal | None, bool]] = []
    if purchased or extra_items or amount is not None or not allow_empty:
        lines = [
            (p.item_id, p.price, share_line(p.shared, mine_by_id[p.item_id]["source"] == "personal")) for p in purchased
        ]
        for extra in extra_items:
            data = extra.model_dump()
            explicit = data.pop("shared")
            data["purchased_at"] = spent_at
            if amount == ZERO:  # a free receipt: the thing cost 0, not «без цены»
                data["price"] = ZERO
            item_id = await items_service.create_unplanned(conn, m.circle_id, m.user_id, data)
            lines.append((item_id, extra.price, share_line(explicit, False)))

        priced_sum = sum((price for _, price, _ in lines if price is not None), ZERO)
        total = amount if amount is not None else priced_sum
        # A receipt of 0 is said out loud: a total of 0, or every line priced 0. The things were given,
        # or someone else paid for them.
        if amount == ZERO and priced_sum > ZERO:
            raise BadRequest(
                "Итог по чеку 0, а у позиций есть цены. Уберите цены или исправьте итог",
                code="amount_below_prices",
                details={"circle_id": m.circle_id},
            )
        every_line_zero = bool(lines) and all(price == ZERO for _, price, _ in lines)
        free = bool(lines) and (amount == ZERO or (amount is None and every_line_zero))
        if total <= 0 and not free:
            raise BadRequest(
                "Укажите сумму по чеку или цены позиций",
                code="amount_required",
                details={"circle_id": m.circle_id},
            )
        if free:  # every line cost 0, not «без цены»
            lines = [(item_id, ZERO, line_shared) for item_id, _, line_shared in lines]
        shared_amount = _shared_part(total, lines, shared)

        expense_id = await repo.insert_expense(
            conn,
            {
                "circle_id": m.circle_id,
                "paid_by_user_id": m.user_id,
                "title": title,
                "amount": total,
                "currency": m.currency,
                "category_id": category_id,
                "place": place,
                "spent_at": spent_at,
                "note": note,
                "is_shared": shared_amount > 0,
                "shared_amount": shared_amount,
            },
        )
        if lines:
            await repo.insert_lines(conn, expense_id, lines)
        if purchased:
            # Before mark_bought, so a rest left on the list keeps the new category too.
            await items_service.set_categories(
                conn, m.circle_id, [(p.category_id, p.item_id) for p in purchased if p.category_given]
            )
            await items_service.mark_bought(
                conn, [p.bought() | ({"price": ZERO} if free else {}) for p in purchased], m.user_id
            )

    bought = {p.item_id for p in purchased}
    leftover = [r for r in mine if r["id"] not in bought]
    kept_personal = [r["id"] for r in leftover if r["source"] == "personal"]
    returned: list[int] = []
    if return_unpurchased:
        returned = [r["id"] for r in leftover if r["source"] != "personal"]
        await items_service.return_unbought(conn, returned)
    else:
        kept_personal = [r["id"] for r in leftover]

    if expense_id is None:
        return None, returned, kept_personal

    await events.publish(
        conn,
        events.PURCHASE_COMPLETED,
        circle_id=m.circle_id,
        expense_id=expense_id,
        user_id=m.user_id,
        item_ids=[item_id for item_id, _, _ in lines],
        returned_ids=returned,
    )
    await events.publish(
        conn,
        events.EXPENSE_ADDED,
        circle_id=m.circle_id,
        expense_id=expense_id,
        user_id=m.user_id,
        amount=total,
        category_id=category_id,
    )
    return expense_id, returned, kept_personal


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
                "is_shared": body.shared,
                "shared_amount": body.amount if body.shared else ZERO,
            },
        )
        await events.publish(
            conn,
            events.EXPENSE_ADDED,
            circle_id=m.circle_id,
            expense_id=expense_id,
            user_id=m.user_id,
            amount=body.amount,
            category_id=body.category_id,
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


def remove_circle_receipts(circle_ids: list[int]) -> None:
    """Receipt photos of deleted circles (account deletion)."""
    base = Path(get_settings().receipts_dir)
    for circle_id in circle_ids:
        shutil.rmtree(base / f"circle_{int(circle_id)}", ignore_errors=True)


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
        rows, _ = await _purchase_rows(conn, m.circle_id, dfrom, dto)
        categories = await items_service.categories_by_ids(
            conn, sorted({r["category_id"] for r in rows if r["category_id"]})
        )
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
        by_category=_by_category(rows, categories),
        by_member=[MemberTotal(user=people.get(r["user_id"]), total=r["total"], count=r["count"]) for r in by_member],
        by_place=[PlaceTotal(place=r["place"] or "Не указано", total=r["total"], count=r["count"]) for r in by_place],
    )


def _split_receipt(
    expense: dict[str, Any], lines: list[dict[str, Any]]
) -> tuple[list[Decimal | None], Decimal, int | None]:
    """How one receipt divides between its lines.

    Returns the amount of every line (None — no price on it), what is left of the receipt and that rest's
    category. Line prices above the receipt (a discount at the till) are scaled down to it. The rest goes
    to the receipt's category, or to the one category all its unpriced lines share.
    """
    amount = Decimal(expense["amount"])
    priced = sum((Decimal(ln["allocated_amount"]) for ln in lines if ln["allocated_amount"] is not None), ZERO)
    parts: list[Decimal | None] = [
        None if ln["allocated_amount"] is None else Decimal(ln["allocated_amount"]) for ln in lines
    ]
    if priced > amount:
        scaled = [None if p is None else (p * amount / priced).quantize(CENT) for p in parts]
        drift = amount - sum((p for p in scaled if p is not None), ZERO)
        last = max(i for i, p in enumerate(scaled) if p is not None)
        scaled[last] = scaled[last] + drift  # kopecks lost to rounding
        parts, priced = scaled, amount
    rest = amount - priced
    rest_category = expense["category_id"]
    if rest_category is None:
        unpriced = {ln["category_id"] for ln, p in zip(lines, parts, strict=True) if p is None}
        if len(unpriced) == 1:
            rest_category = next(iter(unpriced))
    return parts, rest, rest_category


async def _purchase_rows(
    conn: aiomysql.Connection,
    circle_id: int,
    dfrom: datetime,
    dto: datetime,
    *,
    paid_by: int | None = None,
    limit: int | None = None,
) -> tuple[list[dict[str, Any]], bool]:
    """Every bought thing of the period as rows: items, expenses without items, rests of receipts.

    The amounts of the rows add up to the expenses' total, so a category's rows match its sum in the summary.
    """
    expenses = await repo.report_expense_rows(
        conn, circle_id, dfrom, dto, paid_by=paid_by, limit=None if limit is None else limit + 1
    )
    truncated = limit is not None and len(expenses) > limit
    expenses = expenses[:limit] if limit is not None else expenses
    lines_by_expense: dict[int, list[dict[str, Any]]] = {}
    for ln in await repo.report_line_rows(conn, [e["id"] for e in expenses]):
        lines_by_expense.setdefault(ln["expense_id"], []).append(ln)

    rows: list[dict[str, Any]] = []
    for e in expenses:
        common = {
            "expense_id": e["id"],
            "paid_by_user_id": e["paid_by_user_id"],
            "spent_at": e["spent_at"],
            "place": e["place"],
        }
        empty = {"item_id": None, "item_type": None, "source": None, "quantity": None, "unit": None, "unit_price": None}
        lines = lines_by_expense.get(e["id"], [])
        if not lines:
            rows.append(
                common
                | empty
                | {
                    "kind": "expense",
                    "title": e["title"],
                    "amount": Decimal(e["amount"]),
                    "category_id": e["category_id"],
                    "shared": bool(e["is_shared"]),
                }
            )
            continue
        parts, rest, rest_category = _split_receipt(e, lines)
        for ln, part in zip(lines, parts, strict=True):
            rows.append(
                common
                | {
                    "kind": "item",
                    "item_id": ln["item_id"],
                    "title": ln["title"],
                    "item_type": ln["item_type"],
                    "source": ln["source"],
                    "quantity": ln["quantity"],
                    "unit": ln["unit"],
                    "unit_price": ln["unit_price"],
                    "amount": part,
                    "category_id": ln["category_id"] or e["category_id"],
                    "shared": bool(ln["is_shared"]),
                }
            )
        if rest > 0:
            unpriced = [ln["title"] for ln, p in zip(lines, parts, strict=True) if p is None]
            rows.append(
                common
                | empty
                | {
                    "kind": "rest",
                    "title": e["title"] or (", ".join(unpriced[:3]) + ("…" if len(unpriced) > 3 else "")) or None,
                    "amount": rest,
                    "category_id": rest_category,
                    "shared": bool(e["is_shared"]),
                }
            )
    return rows, truncated


def _by_category(rows: list[dict[str, Any]], categories: dict[int, dict[str, Any]]) -> list[CategoryTotal]:
    totals: dict[int | None, Decimal] = {}
    receipts: dict[int | None, set[int]] = {}
    for r in rows:
        if r["amount"] is None:
            continue
        key = r["category_id"] if r["category_id"] in categories else None
        totals[key] = totals.get(key, ZERO) + r["amount"]
        receipts.setdefault(key, set()).add(r["expense_id"])
    return [
        CategoryTotal(
            category_id=key,
            name=categories[key]["name"] if key is not None else "Без категории",
            color=categories[key]["color"] if key is not None else None,
            total=total,
            count=len(receipts[key]),
        )
        for key, total in sorted(totals.items(), key=lambda kv: kv[1], reverse=True)
        if total > 0
    ]


PURCHASES_LIMIT = 1000


async def purchases(
    m: Membership,
    *,
    date_from: datetime | None,
    date_to: datetime | None,
    category_id: int | None,
    uncategorized: bool,
    paid_by: int | None,
    item_type: str | None,
    query: str | None,
    offset: int = 0,
    limit: int | None = None,
) -> PurchasesOut:
    """«Что купили» for a period: every bought item with amount, price per unit, category, who and when.

    Without report access a member sees only what they paid for (as in the list of expenses).
    Totals are of every matching row; ``items`` is the page [offset, offset + limit).
    """
    dfrom, dto = _period(date_from, date_to)
    if not m.can_view_reports:
        paid_by = m.user_id
    async with db.connection() as conn:
        rows, truncated = await _purchase_rows(conn, m.circle_id, dfrom, dto, paid_by=paid_by, limit=PURCHASES_LIMIT)
        categories = await items_service.categories_by_ids(
            conn, sorted({r["category_id"] for r in rows if r["category_id"]})
        )
        needle = (query or "").strip().casefold()

        def keep(r: dict[str, Any]) -> bool:
            category = r["category_id"] if r["category_id"] in categories else None
            if uncategorized and category is not None:
                return False
            if category_id is not None and category != category_id:
                return False
            if item_type is not None and r["item_type"] != item_type:
                return False
            return not needle or needle in (r["title"] or "").casefold()

        rows = [r for r in rows if keep(r)]
        page = rows[offset:] if limit is None else rows[offset : offset + limit]
        next_offset = offset + len(page) if limit is not None and offset + limit < len(rows) else None
        people = await users_service.people(conn, m.user_id, sorted({r["paid_by_user_id"] for r in page}))

    def title(r: dict[str, Any]) -> str:
        if r["title"]:
            return r["title"]
        category = categories.get(r["category_id"])
        return category["name"] if category else ("Остаток чека" if r["kind"] == "rest" else "Расход")

    return PurchasesOut(
        date_from=dfrom,
        date_to=dto,
        currency=m.currency,
        total=sum((r["amount"] for r in rows if r["amount"] is not None), ZERO),
        count=len(rows),
        unpriced=sum(1 for r in rows if r["amount"] is None),
        truncated=truncated,
        next_offset=next_offset,
        items=[
            PurchaseRowOut(
                kind=r["kind"],
                expense_id=r["expense_id"],
                item_id=r["item_id"],
                title=title(r),
                item_type=r["item_type"],
                source=r["source"],
                quantity=r["quantity"],
                unit=r["unit"],
                unit_price=r["unit_price"],
                amount=r["amount"],
                category=items_service.category_out(categories[r["category_id"]])
                if r["category_id"] in categories
                else None,
                paid_by=people.get(r["paid_by_user_id"]),
                spent_at=r["spent_at"],
                place=r["place"],
                shared=r["shared"],
            )
            for r in page
        ],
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


# --- budget ------------------------------------------------------------------


async def month_spent(conn: aiomysql.Connection, circle_id: int) -> Decimal:
    start, end = month_bounds()
    return await repo.spent_between(conn, circle_id, start, end)


async def budget_status(m: Membership) -> BudgetOut:
    start, end = month_bounds()
    async with db.connection() as conn:
        circle = await circles_service.get_circle(conn, m.circle_id)
        spent = await repo.spent_between(conn, m.circle_id, start, end)
    return BudgetOut(
        budget=circle["monthly_budget"] if circle else None,
        spent=spent,
        month_start=start,
        month_end=end,
        currency=m.currency,
    )


# --- who owes whom -----------------------------------------------------------

CENT = Decimal("0.01")


def compute_balances(
    expenses: list[dict[str, Any]], members: list[dict[str, Any]], settlements: list[dict[str, Any]]
) -> dict[int, Decimal]:
    """Each shared expense is split equally between those who were members when it was made.

    Positive balance: the others owe this person. A settlement «A gave B x» moves x from B's side to A's.
    """
    balance: dict[int, Decimal] = {mm["user_id"]: Decimal(0) for mm in members}
    for e in expenses:
        amount = Decimal(e["amount"])
        payer = e["paid_by_user_id"]
        sharers = [mm["user_id"] for mm in members if mm["joined_at"] <= e["spent_at"]] or [payer]
        share = amount / len(sharers)
        balance[payer] = balance.get(payer, Decimal(0)) + amount
        for uid in sharers:
            balance[uid] = balance.get(uid, Decimal(0)) - share
    for s in settlements:
        amount = Decimal(s["amount"])
        balance[s["from_user_id"]] = balance.get(s["from_user_id"], Decimal(0)) + amount
        balance[s["to_user_id"]] = balance.get(s["to_user_id"], Decimal(0)) - amount
    return {uid: v.quantize(CENT) for uid, v in balance.items()}


def simplify(balance: dict[int, Decimal]) -> list[tuple[int, int, Decimal]]:
    """Fewest transfers: repeatedly match the biggest debtor with the biggest creditor."""
    creditors = sorted(((v, u) for u, v in balance.items() if v >= CENT), reverse=True)
    debtors = sorted(((-v, u) for u, v in balance.items() if v <= -CENT), reverse=True)
    transfers: list[tuple[int, int, Decimal]] = []
    ci = di = 0
    cred = [[v, u] for v, u in creditors]
    debt = [[v, u] for v, u in debtors]
    while ci < len(cred) and di < len(debt):
        amount = min(cred[ci][0], debt[di][0])
        if amount >= CENT:
            transfers.append((debt[di][1], cred[ci][1], amount))
        cred[ci][0] -= amount
        debt[di][0] -= amount
        if cred[ci][0] < CENT:
            ci += 1
        if debt[di][0] < CENT:
            di += 1
    return transfers


async def balances(m: Membership) -> BalancesOut:
    async with db.connection() as conn:
        circle = await circles_service.get_circle(conn, m.circle_id)
        enabled = bool(circle and circle["track_balances"])
        if not enabled:
            return BalancesOut(enabled=False, currency=m.currency, balances=[], transfers=[], settlements=[])
        members = await circles_service.members_joined(conn, m.circle_id)
        expenses = await repo.shared_expenses(conn, m.circle_id)
        settlements = await repo.list_settlements(conn, m.circle_id)
        result = compute_balances(expenses, members, settlements)
        transfers = simplify(result)
        recent = settlements[:30]
        ids = set(result) | {u for t in transfers for u in t[:2]}
        ids |= {s["from_user_id"] for s in recent} | {s["to_user_id"] for s in recent}
        people = await users_service.people(conn, m.user_id, sorted(ids))
    return BalancesOut(
        enabled=True,
        currency=m.currency,
        balances=sorted(
            (BalanceOut(user=people.get(uid), amount=v) for uid, v in result.items()),
            key=lambda b: b.amount,
            reverse=True,
        ),
        transfers=[TransferOut(from_user=people.get(f), to_user=people.get(t), amount=a) for f, t, a in transfers],
        settlements=[_settlement_out(m, s, people) for s in recent],
    )


def _settlement_out(m: Membership, s: dict[str, Any], people: dict[int, Any]) -> SettlementOut:
    return SettlementOut(
        id=s["id"],
        from_user=people.get(s["from_user_id"]),
        to_user=people.get(s["to_user_id"]),
        amount=s["amount"],
        note=s["note"],
        created_at=s["created_at"],
        can_delete=s["created_by"] == m.user_id or m.is_owner,
    )


async def add_settlement(m: Membership, body: SettlementIn) -> None:
    from_id = body.from_user_id or m.user_id
    if m.user_id not in (from_id, body.to_user_id):
        raise Forbidden("Записать можно только свой перевод или перевод вам", code="settlement_not_yours")
    if from_id == body.to_user_id:
        raise BadRequest("Выберите другого участника", code="settlement_same_person")
    async with db.transaction() as conn:
        member_ids = {r["user_id"] for r in await circles_service.members_joined(conn, m.circle_id)}
        if from_id not in member_ids or body.to_user_id not in member_ids:
            raise NotFound("Участник не найден", code="member_not_found")
        await repo.insert_settlement(
            conn,
            {
                "circle_id": m.circle_id,
                "from_user_id": from_id,
                "to_user_id": body.to_user_id,
                "amount": body.amount,
                "note": body.note,
                "created_by": m.user_id,
            },
        )


async def delete_settlement(m: Membership, settlement_id: int) -> None:
    async with db.transaction() as conn:
        row = await repo.get_settlement(conn, m.circle_id, settlement_id)
        if row is None:
            raise NotFound("Запись не найдена", code="settlement_not_found")
        if row["created_by"] != m.user_id and not m.is_owner:
            raise Forbidden("Удалить может автор записи или владелец", code="settlement_forbidden")
        await repo.delete_settlement(conn, settlement_id)


sync_stamp = repo.sync_stamp


async def category_month_spent(conn: aiomysql.Connection, category_id: int) -> Decimal:
    start, end = month_bounds()
    return await repo.category_spent_between(conn, category_id, start, end)


# --- quick buttons -----------------------------------------------------------


def _quick_out(r: dict[str, Any]) -> QuickButtonOut:
    return QuickButtonOut(
        id=r["id"], title=r["title"], amount=r["amount"], category_id=r["category_id"], sort_order=r["sort_order"]
    )


async def list_quick_buttons(m: Membership) -> list[QuickButtonOut]:
    async with db.connection() as conn:
        return [_quick_out(r) for r in await repo.list_quick_buttons(conn, m.circle_id, m.user_id)]


async def create_quick_button(m: Membership, body: QuickButtonIn) -> QuickButtonOut:
    async with db.transaction() as conn:
        await items_service.validate_category(conn, m.circle_id, body.category_id)
        existing = await repo.list_quick_buttons(conn, m.circle_id, m.user_id)
        if len(existing) >= 12:
            raise Conflict("Не больше 12 быстрых кнопок", code="quick_buttons_limit")
        button_id = await repo.insert_quick_button(
            conn,
            {
                "circle_id": m.circle_id,
                "user_id": m.user_id,
                "title": body.title,
                "amount": body.amount,
                "category_id": body.category_id,
                "sort_order": len(existing),
            },
        )
        return _quick_out(await repo.get_quick_button(conn, m.circle_id, m.user_id, button_id))


async def _my_button(conn: aiomysql.Connection, m: Membership, button_id: int) -> dict[str, Any]:
    row = await repo.get_quick_button(conn, m.circle_id, m.user_id, button_id)
    if row is None:
        raise NotFound("Кнопка не найдена", code="quick_button_not_found")
    return row


async def update_quick_button(m: Membership, button_id: int, fields: dict[str, Any]) -> QuickButtonOut:
    async with db.transaction() as conn:
        await _my_button(conn, m, button_id)
        if fields.get("category_id") is not None:
            await items_service.validate_category(conn, m.circle_id, fields["category_id"])
        await repo.update_quick_button(conn, button_id, fields)
        return _quick_out(await repo.get_quick_button(conn, m.circle_id, m.user_id, button_id))


async def delete_quick_button(m: Membership, button_id: int) -> None:
    async with db.transaction() as conn:
        await _my_button(conn, m, button_id)
        await repo.delete_quick_button(conn, button_id)


async def use_quick_button(m: Membership, button_id: int, body: QuickUseIn) -> ExpenseOut:
    """One tap → an expense with the button's title, category and amount."""
    async with db.connection() as conn:
        row = await _my_button(conn, m, button_id)
    return await create_expense(
        m,
        ExpenseCreateIn(
            amount=body.amount or row["amount"], category_id=row["category_id"], title=row["title"], note=body.note
        ),
    )


# --- «всё моё»: personal + my part of family circles -------------------------


def _my_share(
    rows: list[dict[str, Any]], members: list[dict[str, Any]], user_id: int, split: bool
) -> list[tuple[Any, Decimal]]:
    """(spent_at, amount) that is mine in a family circle.

    split («кто кому должен» on): what I paid that isn't shared + an equal part of every shared part.
    Otherwise nothing is split: simply what I paid.
    """
    out: list[tuple[Any, Decimal]] = []
    for e in rows:
        amount = Decimal(e["amount"])
        mine = e["paid_by_user_id"] == user_id
        if not split:
            if mine:
                out.append((e["spent_at"], amount))
            continue
        shared = Decimal(e["shared_amount"])
        part = amount - shared if mine else Decimal(0)
        if shared > 0:
            sharers = [mm["user_id"] for mm in members if mm["joined_at"] <= e["spent_at"]] or [e["paid_by_user_id"]]
            if user_id in sharers:
                part += shared / len(sharers)
        if part > 0:
            out.append((e["spent_at"], part))
    return out


async def my_family_spent_between(conn: aiomysql.Connection, user_id: int, dfrom: datetime, dto: datetime) -> Decimal:
    """My part of the family circles' expenses in [dfrom, dto): the same «Моё в семье» as in my_spending."""
    total = Decimal(0)
    for c in await circles_service.list_my_circles(user_id):
        if c.kind != "family":
            continue
        members = await circles_service.members_joined(conn, c.id)
        rows = await repo.expenses_between(conn, c.id, dfrom, dto)
        total += sum((a for _, a in _my_share(rows, members, user_id, c.track_balances)), Decimal(0))
    return total


async def my_spending(user_id: int, month: str | None) -> SpendingOut:
    today = localtime.today()
    year, mon = (int(month[:4]), int(month[5:7])) if month else (today.year, today.month)
    prev_year, prev_mon = (year, mon - 1) if mon > 1 else (year - 1, 12)
    start, end = localtime.month_bounds_of(year, mon)
    pstart, pend = localtime.month_bounds_of(prev_year, prev_mon)

    circles = await circles_service.list_my_circles(user_id)
    personal = next((c for c in circles if c.kind == "personal"), None)
    families = [c for c in circles if c.kind == "family"]
    currency = personal.currency if personal else (families[0].currency if families else "TJS")

    by_day: dict[Any, Decimal] = {}
    by_category: dict[int | None, Decimal] = {}
    own = family_share = prev_total = Decimal(0)
    family_out: list[SpendingCircleOut] = []
    categories: list[dict[str, Any]] = []
    async with db.connection() as conn:
        if personal is not None:
            for e in await repo.expenses_between(conn, personal.id, start, end):
                amount = Decimal(e["amount"])
                own += amount
                by_category[e["category_id"]] = by_category.get(e["category_id"], Decimal(0)) + amount
                day = localtime.local_date(e["spent_at"])
                by_day[day] = by_day.get(day, Decimal(0)) + amount
            prev_total += sum(
                (Decimal(e["amount"]) for e in await repo.expenses_between(conn, personal.id, pstart, pend)),
                Decimal(0),
            )
            categories = await items_service.category_rows(conn, personal.id, own_only=True)
        for c in families:
            members = await circles_service.members_joined(conn, c.id)
            share = Decimal(0)
            split = c.track_balances
            rows = await repo.expenses_between(conn, c.id, start, end)
            for spent_at, amount in _my_share(rows, members, user_id, split):
                share += amount
                day = localtime.local_date(spent_at)
                by_day[day] = by_day.get(day, Decimal(0)) + amount
            prev_rows = await repo.expenses_between(conn, c.id, pstart, pend)
            prev_total += sum((a for _, a in _my_share(prev_rows, members, user_id, split)), Decimal(0))
            if share:
                family_share += share
                family_out.append(
                    SpendingCircleOut(
                        circle_id=c.id, name=c.name, share=share.quantize(CENT), mode="share" if split else "paid"
                    )
                )

    category_out = [
        SpendingCategoryOut(
            category_id=cat["id"],
            name=cat["name"],
            icon=cat["icon"],
            color=cat["color"],
            spent=by_category.get(cat["id"], Decimal(0)).quantize(CENT),
            limit=cat["monthly_limit"],
        )
        for cat in categories
    ]
    known = {cat["id"] for cat in categories}
    other = sum((v for k, v in by_category.items() if k not in known), Decimal(0))
    if other:
        category_out.append(
            SpendingCategoryOut(category_id=None, name="Без категории", icon=None, color=None, spent=other, limit=None)
        )
    category_out.sort(key=lambda x: x.spent, reverse=True)
    return SpendingOut(
        currency=currency,
        month=f"{year:04d}-{mon:02d}",
        total=(own + family_share).quantize(CENT),
        own=own.quantize(CENT),
        family_share=family_share.quantize(CENT),
        prev_total=prev_total.quantize(CENT),
        categories=category_out,
        family=family_out,
        days=[SpendingDayOut(day=d, amount=v.quantize(CENT)) for d, v in sorted(by_day.items())],
    )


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
