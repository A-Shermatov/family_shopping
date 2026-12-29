import hashlib
from decimal import ROUND_HALF_UP, Decimal
from typing import Any

import aiomysql

from app.core import events, localtime
from app.core.db import db
from app.core.errors import BadRequest, Conflict, Forbidden, NotFound
from app.core.security import utcnow
from app.modules.circles.deps import Membership
from app.modules.items import repository as repo
from app.modules.items.schemas import (
    CategoryOut,
    ClaimOut,
    ItemOut,
    ItemsSummaryOut,
    RecurringOut,
    SuggestionOut,
    UnavailableItem,
)
from app.modules.users import service as users_service

# --- categories --------------------------------------------------------------


def category_out(row: dict[str, Any]) -> CategoryOut:
    return CategoryOut(
        id=row["id"],
        name=row["name"],
        item_type=row["item_type"],
        color=row["color"],
        icon=row["icon"],
        monthly_limit=row["monthly_limit"],
        is_global=row["circle_id"] is None,
    )


async def list_categories(m: Membership) -> list[CategoryOut]:
    """In «Моё» only the user's own categories (the global ones are about groceries)."""
    async with db.connection() as conn:
        rows = await repo.list_categories(conn, m.circle_id, own_only=m.is_personal)
        return [category_out(r) for r in rows]


async def create_category(m: Membership, data: dict[str, Any]) -> CategoryOut:
    async with db.transaction() as conn:
        category_id = await repo.create_category(conn, circle_id=m.circle_id, **data)
        return category_out(await repo.get_category(conn, category_id))


async def update_category(m: Membership, category_id: int, fields: dict[str, Any]) -> CategoryOut:
    # name/icon/color can't be cleared; the limit can (null = no limit)
    fields = {k: v for k, v in fields.items() if v is not None or k == "monthly_limit"}
    async with db.transaction() as conn:
        row = await repo.get_category(conn, category_id)
        if row is None or row["circle_id"] != m.circle_id or row["is_archived"]:
            raise NotFound("Категория не найдена", code="category_not_found")
        await repo.update_category(conn, category_id, fields)
        return category_out(await repo.get_category(conn, category_id))


async def archive_category(m: Membership, category_id: int) -> None:
    async with db.transaction() as conn:
        row = await repo.get_category(conn, category_id)
        if row is None or row["circle_id"] != m.circle_id:
            raise NotFound("Категория не найдена", code="category_not_found")
        await repo.update_category(conn, category_id, {"is_archived": True})


async def validate_category(conn: aiomysql.Connection, circle_id: int, category_id: int | None) -> None:
    """Public: the category must be global or belong to this circle."""
    if category_id is None:
        return
    row = await repo.get_category(conn, category_id)
    if row is None or row["is_archived"] or (row["circle_id"] is not None and row["circle_id"] != circle_id):
        raise BadRequest("Категория не найдена", code="category_invalid")


# --- presentation ------------------------------------------------------------


def _can_edit(m: Membership, row: dict[str, Any]) -> bool:
    if row["status"] in ("purchased", "cancelled"):
        return False
    if row["status"] == "assigned" and row["assignee_id"] != m.user_id:
        return m.is_manager
    return row["created_by"] == m.user_id or m.is_manager


def _is_new(m: Membership, row: dict[str, Any], seen: Any) -> bool:
    """Someone else added it to the shared list after I last looked at it."""
    return (
        seen is not None and row["source"] != "personal" and row["created_by"] != m.user_id and row["created_at"] > seen
    )


async def items_out(
    conn: aiomysql.Connection, m: Membership, rows: list[dict[str, Any]], *, seen: Any = None
) -> list[ItemOut]:
    people = await users_service.people(
        conn, m.user_id, [r["created_by"] for r in rows] + [r["assignee_id"] for r in rows if r["assignee_id"]]
    )
    categories = await repo.categories_by_ids(conn, sorted({r["category_id"] for r in rows if r["category_id"]}))
    return [
        ItemOut(
            id=r["id"],
            title=r["title"],
            item_type=r["item_type"],
            quantity=r["quantity"],
            unit=r["unit"],
            category=category_out(categories[r["category_id"]]) if r["category_id"] in categories else None,
            note=r["note"],
            is_urgent=bool(r["is_urgent"]),
            price=r["price"],
            unit_price=r["unit_price"],
            preferred_place=r["preferred_place"],
            source=r["source"],
            status=r["status"],
            created_by=people.get(r["created_by"]),
            assignee=people.get(r["assignee_id"]) if r["assignee_id"] else None,
            assigned_at=r["assigned_at"],
            carry_over_count=r["carry_over_count"],
            purchased_at=r["purchased_at"],
            created_at=r["created_at"],
            can_edit=_can_edit(m, r),
            is_new=_is_new(m, r, seen),
        )
        for r in rows
    ]


# --- queries -----------------------------------------------------------------


async def list_items(
    m: Membership,
    *,
    statuses: list[str],
    mine: bool,
    item_type: str | None,
    urgent: bool | None,
    cursor: int | None,
    limit: int,
) -> tuple[list[ItemOut], int | None]:
    async with db.connection() as conn:
        rows = await repo.list_items(
            conn,
            circle_id=m.circle_id,
            viewer_id=m.user_id,
            statuses=statuses,
            assignee_id=m.user_id if mine else None,
            item_type=item_type,
            urgent=urgent,
            cursor=cursor,
            limit=limit + 1,
        )
        next_cursor = rows[limit - 1]["id"] if len(rows) > limit else None
        seen = await repo.seen_at(conn, m.user_id, m.circle_id)
        return await items_out(conn, m, rows[:limit], seen=seen), next_cursor


async def summary(m: Membership) -> ItemsSummaryOut:
    start, end = localtime.day_bounds()
    async with db.connection() as conn:
        row = await repo.list_summary(conn, m.circle_id, m.user_id, start, end)
    return ItemsSummaryOut(
        open=int(row["open"]),
        urgent=int(row["urgent"]),
        open_sum=Decimal(row["open_sum"]),
        taken=int(row["taken"]),
        added_today=int(row["added_today"]),
    )


async def mark_seen(m: Membership) -> None:
    """The person has looked at the shared list: nothing in it is «новое» for them any more.

    Other modules react to ``LIST_SEEN`` (notifications take the «добавил(а)» pushes
    of this circle out of the shade on all the person's phones).
    """
    async with db.transaction() as conn:
        since = await repo.seen_at(conn, m.user_id, m.circle_id, for_update=True)
        now = utcnow()
        await repo.mark_seen(conn, m.user_id, m.circle_id, now)
        await events.publish(conn, events.LIST_SEEN, circle_id=m.circle_id, user_id=m.user_id, since=since, until=now)


async def get_item(m: Membership, item_id: int) -> ItemOut:
    async with db.connection() as conn:
        row = await repo.get_item(conn, m.circle_id, item_id)
        if row is None or (row["source"] == "personal" and row["created_by"] != m.user_id):
            raise NotFound("Позиция не найдена", code="item_not_found")
        return (await items_out(conn, m, [row]))[0]


# --- commands ----------------------------------------------------------------


CENT = Decimal("0.01")


def _line_price(unit_price: Decimal | None, quantity: Decimal | None) -> Decimal | None:
    """Total for the line from a per-unit price: quantity × unit price (one unit if no quantity)."""
    if unit_price is None:
        return None
    return (unit_price * (quantity or Decimal(1))).quantize(CENT, rounding=ROUND_HALF_UP)


async def _insert_item(conn: aiomysql.Connection, m: Membership, data: dict[str, Any]) -> tuple[int, bool]:
    return await _insert_for(conn, m.circle_id, m.user_id, data)


async def _insert_for(
    conn: aiomysql.Connection, circle_id: int, user_id: int, data: dict[str, Any]
) -> tuple[int, bool]:
    data = dict(data)
    personal = data.pop("personal", False)
    if data.get("unit_price") is not None:
        data["price"] = _line_price(data["unit_price"], data.get("quantity"))
    await validate_category(conn, circle_id, data.get("category_id"))
    row_data = {**data, "circle_id": circle_id, "created_by": user_id}
    if personal:
        row_data |= {"source": "personal", "status": "assigned", "assignee_id": user_id, "assigned_at": utcnow()}
    return await repo.create_item(conn, row_data), personal


async def create_items(m: Membership, items: list[dict[str, Any]]) -> list[ItemOut]:
    """Add one or many items in a single transaction (one push for the whole batch)."""
    async with db.transaction() as conn:
        created: list[int] = []
        shared: list[int] = []
        urgent = False
        for data in items:
            item_id, personal = await _insert_item(conn, m, data)
            created.append(item_id)
            if not personal:
                shared.append(item_id)
                urgent = urgent or bool(data.get("is_urgent"))
        if shared:
            await events.publish(
                conn, events.ITEMS_CREATED, circle_id=m.circle_id, item_ids=shared, user_id=m.user_id, urgent=urgent
            )
        return await items_out(conn, m, await repo.get_items(conn, created))


async def create_item(m: Membership, data: dict[str, Any]) -> ItemOut:
    return (await create_items(m, [data]))[0]


async def update_item(m: Membership, item_id: int, fields: dict[str, Any]) -> ItemOut:
    # These columns are NOT NULL: a null in the request means "leave as is".
    for key in ("title", "item_type", "is_urgent"):
        if fields.get(key, "") is None:
            fields.pop(key)
    async with db.transaction() as conn:
        row = await repo.get_item(conn, m.circle_id, item_id, for_update=True)
        if row is None or (row["source"] == "personal" and row["created_by"] != m.user_id):
            raise NotFound("Позиция не найдена", code="item_not_found")
        if not _can_edit(m, row):
            raise Forbidden("Эту позицию нельзя изменить", code="item_not_editable")
        if "category_id" in fields:
            await validate_category(conn, m.circle_id, fields["category_id"])
        # Keep price = quantity × unit price when either side changes.
        unit_price = fields["unit_price"] if "unit_price" in fields else row["unit_price"]
        if unit_price is not None and ("unit_price" in fields or "quantity" in fields):
            quantity = fields["quantity"] if "quantity" in fields else row["quantity"]
            fields["price"] = _line_price(unit_price, quantity)
        elif "price" in fields and "unit_price" not in fields:
            fields["unit_price"] = None  # a total typed by hand replaces the per-unit price
        await repo.update_item(conn, item_id, fields)
        row = await repo.get_item(conn, m.circle_id, item_id)
        return (await items_out(conn, m, [row]))[0]


async def cancel_item(m: Membership, item_id: int) -> None:
    async with db.transaction() as conn:
        row = await repo.get_item(conn, m.circle_id, item_id, for_update=True)
        if row is None or (row["source"] == "personal" and row["created_by"] != m.user_id):
            raise NotFound("Позиция не найдена", code="item_not_found")
        if row["status"] == "purchased":
            raise Conflict("Купленную позицию нельзя удалить", code="item_purchased")
        if row["created_by"] != m.user_id and not m.is_manager:
            raise Forbidden("Удалить может автор или владелец круга", code="item_not_yours")
        await repo.set_cancelled(conn, [item_id])


async def claim(m: Membership, item_ids: list[int] | None) -> ClaimOut:
    """Atomically take open items into work.

    Rows are locked with SELECT ... FOR UPDATE, so when two people tap «Взять»
    at the same moment exactly one of them gets each item; the other receives it
    in ``unavailable`` together with who took it.
    """
    async with db.transaction() as conn:
        if item_ids is None:
            locked = await repo.lock_open_items(conn, m.circle_id)
            requested = [r["id"] for r in locked]
        else:
            locked = await repo.lock_items(conn, m.circle_id, item_ids)
            requested = item_ids
        by_id = {r["id"]: r for r in locked}

        claimable: list[int] = []
        unavailable: list[dict[str, Any]] = []
        for item_id in requested:
            row = by_id.get(item_id)
            if row is None or (row["source"] == "personal" and row["created_by"] != m.user_id):
                unavailable.append({"id": item_id, "reason": "not_found"})
            elif row["status"] == "open":
                claimable.append(item_id)
            elif row["status"] == "assigned" and row["assignee_id"] == m.user_id:
                claimable.append(item_id)  # already mine: idempotent
            elif row["status"] == "assigned":
                unavailable.append({"id": item_id, "reason": "already_taken", "assignee_id": row["assignee_id"]})
            else:
                unavailable.append({"id": item_id, "reason": row["status"]})

        newly = [i for i in claimable if by_id[i]["status"] == "open"]
        if newly:
            await repo.assign(conn, newly, m.user_id)
            await events.publish(conn, events.ITEMS_CLAIMED, circle_id=m.circle_id, item_ids=newly, user_id=m.user_id)

        people = await users_service.people(
            conn, m.user_id, [u["assignee_id"] for u in unavailable if u.get("assignee_id")]
        )
        claimed_rows = await repo.get_items(conn, claimable)
        return ClaimOut(
            claimed=await items_out(conn, m, claimed_rows),
            unavailable=[
                UnavailableItem(id=u["id"], reason=u["reason"], assignee=people.get(u.get("assignee_id")))
                for u in unavailable
            ],
        )


async def release(m: Membership, item_ids: list[int]) -> list[ItemOut]:
    """«Вернуть в общий список»: give up items early without buying them."""
    async with db.transaction() as conn:
        locked = await repo.lock_items(conn, m.circle_id, item_ids)
        mine = [r["id"] for r in locked if r["status"] == "assigned" and r["assignee_id"] == m.user_id]
        if len(mine) != len(item_ids):
            raise Conflict("Можно вернуть только свои позиции в работе", code="items_not_yours")
        await repo.return_to_pool(conn, mine, carry_over=False)
        return await items_out(conn, m, await repo.get_items(conn, mine))


# --- public interface for the expenses module -------------------------------


async def lock_my_assigned(conn: aiomysql.Connection, circle_id: int, user_id: int) -> list[dict[str, Any]]:
    return await repo.lock_assigned_to(conn, circle_id, user_id)


def _unit_key(unit: str | None) -> str:
    return (unit or "").strip().lower().rstrip(".")


def rest_of(
    asked_qty: Decimal | None, asked_unit: str | None, bought_qty: Decimal | None, bought_unit: str | None
) -> Decimal | None:
    """What is left of a request after a partial purchase, or None when nothing is left or it can't be told.

    Only the same unit can be compared («2 кг» and «1,5 кг»); an empty unit on the purchase means the request's unit.
    """
    if asked_qty is None or bought_qty is None:
        return None
    if bought_unit is not None and _unit_key(bought_unit) != _unit_key(asked_unit):
        return None
    left = Decimal(asked_qty) - Decimal(bought_qty)
    return left if left > 0 else None


async def set_categories(conn: aiomysql.Connection, circle_id: int, changes: list[tuple[int | None, int]]) -> None:
    """Checkout: each item's own category, as chosen in its window. The items must be locked."""
    for category_id in {c for c, _ in changes}:
        await validate_category(conn, circle_id, category_id)
    await repo.set_categories(conn, changes)


async def mark_bought(conn: aiomysql.Connection, lines: list[dict[str, Any]], user_id: int) -> list[int]:
    """Checkout: the ticked items become ``purchased`` with what was actually bought.

    Each line: item_id, price (sum), quantity, unit, unit_price, rest. The items must already be
    locked (``lock_my_assigned``). With ``rest = "keep"`` and less bought than asked, the rest stays
    on the list as its own item: a shared request goes back to the shared list, my own wish stays mine.
    Returns the ids of those rest items.
    """
    if not lines:
        return []
    rows = {r["id"]: r for r in await repo.get_items(conn, [ln["item_id"] for ln in lines])}
    updates: list[dict[str, Any]] = []
    rest_ids: list[int] = []
    for ln in lines:
        item = rows[ln["item_id"]]
        quantity = ln.get("quantity")
        unit = ln.get("unit") or (item["unit"] if quantity is not None else None)
        price = ln.get("price")
        unit_price = ln.get("unit_price")
        if price is None and quantity is not None and item["unit_price"] is not None and unit_price is None:
            # Bought another amount at the asked unit price: the stored sum follows the amount.
            price = _line_price(item["unit_price"], quantity)
        left = rest_of(item["quantity"], item["unit"], quantity, ln.get("unit"))
        if ln.get("rest") == "keep":
            if left is None:
                raise BadRequest(
                    "Остаток можно оставить, только если купили меньше, чем просили, в тех же единицах",
                    code="rest_not_applicable",
                    details={"item_id": item["id"]},
                )
            rest_ids.append(await _create_rest(conn, item, left, user_id))
        updates.append({"id": item["id"], "price": price, "quantity": quantity, "unit": unit, "unit_price": unit_price})
    await repo.mark_bought(conn, updates, user_id)
    return rest_ids


async def _create_rest(conn: aiomysql.Connection, item: dict[str, Any], left: Decimal, user_id: int) -> int:
    """The part of a request that wasn't bought: same title, category and day, the remaining amount."""
    data: dict[str, Any] = {
        key: item[key]
        for key in (
            "circle_id",
            "title",
            "item_type",
            "unit",
            "category_id",
            "note",
            "is_urgent",
            "unit_price",
            "preferred_place",
            "created_by",
            "created_at",
        )
    }
    data |= {
        "quantity": left,
        "price": _line_price(item["unit_price"], left),
        "carry_over_count": item["carry_over_count"] + 1,
    }
    if item["source"] == "personal":
        data |= {"source": "personal", "status": "assigned", "assignee_id": user_id, "assigned_at": utcnow()}
    else:
        data |= {"source": "request", "status": "open"}
    return await repo.create_item(conn, data)


async def return_unbought(conn: aiomysql.Connection, item_ids: list[int]) -> None:
    """Checkout: unbought shared items go back to the pool with carry_over_count + 1."""
    await repo.return_to_pool(conn, item_ids, carry_over=True)


async def create_unplanned(conn: aiomysql.Connection, circle_id: int, user_id: int, data: dict[str, Any]) -> int:
    await validate_category(conn, circle_id, data.get("category_id"))
    return await repo.create_item(
        conn,
        {
            **data,
            "circle_id": circle_id,
            "created_by": user_id,
            "assignee_id": user_id,
            "source": "unplanned",
            "status": "purchased",
        },
    )


get_items_by_ids = repo.get_items

# Raw category access for the platform admin module.
category_rows = repo.list_categories
get_category_row = repo.get_category
create_category_row = repo.create_category
update_category_row = repo.update_category
categories_by_ids = repo.categories_by_ids


async def revert_purchase(conn: aiomysql.Connection, item_ids: list[int]) -> None:
    """An expense was deleted: its items become open requests again, unplanned ones disappear."""
    await repo.revert_purchased(conn, item_ids)


async def admin_delete_item(conn: aiomysql.Connection, item_id: int) -> None:
    if not await repo.delete_item(conn, item_id):
        raise NotFound("Позиция не найдена", code="item_not_found")


# --- event handlers ----------------------------------------------------------


@events.subscribe(events.MEMBER_REMOVED)
async def _on_member_removed(conn: aiomysql.Connection, *, circle_id: int, user_id: int, reason: str) -> None:
    """A member left, was removed or blocked: shared items they held go back to everyone."""
    shared = await repo.shared_assigned_ids(conn, circle_id, user_id)
    await repo.return_to_pool(conn, shared, carry_over=False)
    if reason in ("left", "removed"):
        # Their personal wishes have no owner in this circle any more.
        await repo.set_cancelled(conn, await repo.personal_assigned_ids(conn, circle_id, user_id))


# --- suggestions -------------------------------------------------------------


async def suggestions(m: Membership, query: str | None, limit: int) -> list[SuggestionOut]:
    q = (query or "").strip() or None
    async with db.connection() as conn:
        rows = await repo.suggestions(conn, m.circle_id, m.user_id, q, limit)
    return [
        SuggestionOut(
            title=r["title"],
            item_type=r["item_type"],
            quantity=r["quantity"],
            unit=r["unit"],
            category_id=r["category_id"],
            price=r["price"],
            unit_price=r["unit_price"],
            preferred_place=r["preferred_place"],
            times=int(r["times"]),
            in_list=bool(r["in_list"]),
        )
        for r in rows
    ]


async def sync_version(m: Membership) -> str:
    """Changes whenever the list, expenses, settlements, incomes, members or circle settings change."""
    from app.modules.circles import service as circles_service  # local imports: avoid cycles
    from app.modules.expenses import service as expenses_service
    from app.modules.incomes import service as incomes_service

    async with db.connection() as conn:
        parts = [
            await repo.sync_stamp(conn, m.circle_id),
            await expenses_service.sync_stamp(conn, m.circle_id),
            await incomes_service.sync_stamp(conn, m.circle_id),
            str(await circles_service.get_circle(conn, m.circle_id)),
            str(await circles_service.members_joined(conn, m.circle_id)),
        ]
    return hashlib.blake2b("|".join(parts).encode(), digest_size=8).hexdigest()


# --- repeating items ---------------------------------------------------------

ITEM_FIELDS = ("title", "item_type", "quantity", "unit", "category_id", "note", "unit_price", "preferred_place")


def _rule_can_edit(m: Membership, row: dict[str, Any]) -> bool:
    return row["created_by"] == m.user_id or m.is_manager


async def _recurring_out(conn: aiomysql.Connection, m: Membership, rows: list[dict[str, Any]]) -> list[RecurringOut]:
    people = await users_service.people(conn, m.user_id, [r["created_by"] for r in rows])
    categories = await repo.categories_by_ids(conn, sorted({r["category_id"] for r in rows if r["category_id"]}))
    return [
        RecurringOut(
            id=r["id"],
            title=r["title"],
            item_type=r["item_type"],
            quantity=r["quantity"],
            unit=r["unit"],
            category=category_out(categories[r["category_id"]]) if r["category_id"] in categories else None,
            price=r["price"],
            unit_price=r["unit_price"],
            preferred_place=r["preferred_place"],
            personal=bool(r["personal"]),
            period=r["period"],
            every_n=r["every_n"],
            next_run_on=r["next_run_on"],
            is_active=bool(r["is_active"]),
            created_by=people.get(r["created_by"]),
            can_edit=_rule_can_edit(m, r),
        )
        for r in rows
        # Someone else's personal routine is private.
        if not r["personal"] or r["created_by"] == m.user_id
    ]


def _rule_item(rule: dict[str, Any]) -> dict[str, Any]:
    data = {k: rule[k] for k in ITEM_FIELDS}
    if rule["unit_price"] is None:
        data["price"] = rule["price"]
    data["personal"] = bool(rule["personal"])
    return data


async def list_recurring(m: Membership) -> list[RecurringOut]:
    async with db.connection() as conn:
        return await _recurring_out(conn, m, await repo.list_recurring(conn, m.circle_id))


async def create_recurring(m: Membership, data: dict[str, Any]) -> RecurringOut:
    data = dict(data)
    create_now = data.pop("create_now")
    start_on = data.pop("start_on") or localtime.today()
    if data.get("unit_price") is not None:
        data["price"] = None
    async with db.transaction() as conn:
        await validate_category(conn, m.circle_id, data.get("category_id"))
        next_run = start_on
        if create_now:
            await _insert_for(conn, m.circle_id, m.user_id, _rule_item(data | {"personal": data["personal"]}))
            next_run = localtime.add_period(max(start_on, localtime.today()), data["period"], data["every_n"])
        rule_id = await repo.create_recurring(
            conn, {**data, "circle_id": m.circle_id, "created_by": m.user_id, "next_run_on": next_run}
        )
        row = await repo.get_recurring(conn, m.circle_id, rule_id)
        return (await _recurring_out(conn, m, [row]))[0]


async def _editable_rule(conn: aiomysql.Connection, m: Membership, rule_id: int) -> dict[str, Any]:
    row = await repo.get_recurring(conn, m.circle_id, rule_id, for_update=True)
    if row is None or (row["personal"] and row["created_by"] != m.user_id):
        raise NotFound("Повтор не найден", code="recurring_not_found")
    if not _rule_can_edit(m, row):
        raise Forbidden("Изменить может автор или администратор круга", code="recurring_forbidden")
    return row


async def update_recurring(m: Membership, rule_id: int, fields: dict[str, Any]) -> RecurringOut:
    async with db.transaction() as conn:
        await _editable_rule(conn, m, rule_id)
        if "unit_price" in fields and fields["unit_price"] is not None:
            fields["price"] = None
        elif fields.get("price") is not None:
            fields["unit_price"] = None
        await repo.update_recurring(conn, rule_id, fields)
        row = await repo.get_recurring(conn, m.circle_id, rule_id)
        return (await _recurring_out(conn, m, [row]))[0]


async def delete_recurring(m: Membership, rule_id: int) -> None:
    async with db.transaction() as conn:
        await _editable_rule(conn, m, rule_id)
        await repo.delete_recurring(conn, rule_id)


async def run_due_recurring(limit: int = 100) -> int:
    """Worker job: add the items whose time has come. Returns how many rules were processed."""
    today = localtime.today()
    async with db.transaction() as conn:
        rules = await repo.lease_due_recurring(conn, today, limit)
        for rule in rules:
            # Don't pile up: if the previous one is still in the list, just move on to the next date.
            if not await repo.has_active_title(conn, rule["circle_id"], rule["title"]):
                item_id, personal = await _insert_for(conn, rule["circle_id"], rule["created_by"], _rule_item(rule))
                if not personal:
                    await events.publish(
                        conn,
                        events.ITEMS_CREATED,
                        circle_id=rule["circle_id"],
                        item_ids=[item_id],
                        user_id=rule["created_by"],
                        urgent=False,
                        recurring=True,
                    )
            next_run = rule["next_run_on"]
            while next_run <= today:
                next_run = localtime.add_period(next_run, rule["period"], rule["every_n"])
            await repo.update_recurring(conn, rule["id"], {"next_run_on": next_run})
    return len(rules)
