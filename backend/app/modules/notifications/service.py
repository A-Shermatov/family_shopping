"""Push notifications: device registration, the outbox, and reactions to domain events.

Notifications are written to ``notification_outbox`` inside the same transaction
as the change that caused them, so a rolled-back action never sends a push.
The worker (``python -m app.worker``) delivers them.
"""

import json
import logging
from datetime import UTC, datetime, time, timedelta
from decimal import Decimal
from typing import Any
from zoneinfo import ZoneInfo

import aiomysql

from app.core import events
from app.core.config import get_settings
from app.core.db import db
from app.core.grammar import past
from app.core.security import utcnow
from app.modules.circles import service as circles_service
from app.modules.expenses import service as expenses_service
from app.modules.items import service as items_service
from app.modules.notifications import repository as repo
from app.modules.notifications.push import PushSender
from app.modules.users import service as users_service

log = logging.getLogger("app.notifications")

MAX_ATTEMPTS = 6
LEASE_SECONDS = 120

# New items in the shared list go out at once (the worker picks them up within
# WORKER_POLL_SECONDS); additions made before that are still merged into the same push.
# At night (if the person keeps «Тихие часы» on) they wait until morning.
NEW_ITEMS_DELAY = timedelta(seconds=0)
QUIET_FROM = time(23, 0)
QUIET_UNTIL = time(7, 0)
MAX_ITEM_IDS = 50


# --- devices -----------------------------------------------------------------


async def register_device(user_id: int, token: str, platform: str) -> None:
    async with db.transaction() as conn:
        await repo.upsert_device(conn, user_id, token, platform)


async def unregister_device(user_id: int, token: str) -> None:
    async with db.transaction() as conn:
        await repo.delete_device(conn, user_id, token)


# --- enqueue -----------------------------------------------------------------


async def notify(
    conn: aiomysql.Connection,
    user_ids: list[int],
    *,
    kind: str,
    title: str,
    body: str,
    data: dict[str, Any] | None = None,
    flag: str | None = None,
) -> None:
    """Queue the same message for several users (respecting their notification settings)."""
    recipients = sorted(set(user_ids))
    if flag:
        recipients = await users_service.recipients_with_flag(conn, recipients, flag)
    await repo.enqueue(conn, [(uid, kind, title, body, data) for uid in recipients])


async def _notify_each(
    conn: aiomysql.Connection,
    user_ids: list[int],
    *,
    actor_id: int,
    kind: str,
    flag: str,
    title: str,
    body_template: str,
    data: dict[str, Any],
    verb: str = "",
    tag: str | None = None,
) -> None:
    """Queue a message whose text names the actor as each recipient sees them (their alias).

    ``{verb}`` in the template becomes ``verb`` agreeing with the actor's gender («взял» / «взяла» / «взял(а)»).
    ``tag`` marks the notification in the shade so it can be replaced or taken away later.
    """
    recipients = await users_service.recipients_with_flag(conn, sorted(set(user_ids) - {actor_id}), flag)
    rows = []
    for uid in recipients:
        name, gender = await users_service.name_and_gender(conn, uid, actor_id)
        rows.append((uid, kind, title, body_template.format(name=name, verb=past(verb, gender)), data))
    if tag is None:
        await repo.enqueue(conn, rows)
        return
    now = utcnow()
    for uid, kind_, title_, body, data_ in rows:
        await repo.enqueue_collapsible(conn, uid, kind_, title_, body, data_ or {}, tag, now)


def _titles(items: list[dict[str, Any]], limit: int = 4) -> str:
    names = [i["title"] for i in items[:limit]]
    rest = len(items) - limit
    return ", ".join(names) + (f" и ещё {rest}" if rest > 0 else "")


# --- event handlers ----------------------------------------------------------


def _item_label(item: dict[str, Any]) -> str:
    """«Молоко 2 л», «Яйца 10 шт», «Хлеб»."""
    label = item["title"]
    qty = item.get("quantity")
    if qty is not None:
        text = f"{Decimal(qty).normalize():f}"
        if text != "1" or item.get("unit"):
            label += f" {text}"
    if item.get("unit"):
        label += f" {item['unit']}"
    return label


def _labels(items: list[dict[str, Any]], limit: int = 4) -> str:
    names = [_item_label(i) for i in items[:limit]]
    rest = len(items) - limit
    return ", ".join(names) + (f" и ещё {rest}" if rest > 0 else "")


def _send_at(now: datetime, quiet: bool) -> datetime:
    """When a new-items push should go out (naive UTC): now, or at 07:00 if that falls in quiet hours."""
    at = now + NEW_ITEMS_DELAY
    if not quiet:
        return at
    tz = ZoneInfo(get_settings().app_timezone)
    local = at.replace(tzinfo=UTC).astimezone(tz)
    if local.time() >= QUIET_FROM or local.time() < QUIET_UNTIL:
        morning = local.date() if local.time() < QUIET_UNTIL else local.date() + timedelta(days=1)
        at = datetime.combine(morning, QUIET_UNTIL, tzinfo=tz).astimezone(UTC).replace(tzinfo=None)
    return at


async def _queue_new_items(
    conn: aiomysql.Connection, circle: dict[str, Any], items: list[dict[str, Any]], *, actor_id: int, recurring: bool
) -> None:
    """«Мама добавила: Молоко 2 л, Хлеб» to everyone else in the circle, merged per author while still queued."""
    if circle["kind"] == "personal":
        return
    others = sorted(set(await circles_service.active_member_ids(conn, circle["id"])) - {actor_id})
    recipients = await users_service.recipients_with_flag(conn, others, "new_items")
    if not recipients:
        return
    quiet = set(await users_service.recipients_with_flag(conn, recipients, "quiet_hours"))
    key = f"items_added:{circle['id']}:{'auto' if recurring else actor_id}"
    now = utcnow()
    new_ids = [i["id"] for i in items]
    for uid in recipients:
        pending = await repo.pending_collapsed(conn, uid, key)
        ids = new_ids
        if pending is not None:
            raw = pending["data_json"]
            old = json.loads(raw) if isinstance(raw, str | bytes) else (raw or {})
            ids = [*[int(i) for i in old.get("item_ids", [])], *new_ids][-MAX_ITEM_IDS:]
        shown = await items_service.get_items_by_ids(conn, ids) if pending is not None else items
        if recurring:
            body = "По расписанию: " + _labels(shown)
        else:
            name, gender = await users_service.name_and_gender(conn, uid, actor_id)
            body = f"{name} {past('добавил', gender)}: " + _labels(shown)
        data = {"type": "items_added", "circle_id": circle["id"], "item_ids": ids}
        if pending is not None:
            await repo.update_pending(conn, pending["id"], circle["name"], body, data)
        else:
            await repo.enqueue_collapsible(
                conn, uid, "items_added", circle["name"], body, data, key, _send_at(now, uid in quiet)
            )


@events.subscribe(events.ITEMS_CREATED)
async def _on_items_created(
    conn: aiomysql.Connection,
    *,
    circle_id: int,
    item_ids: list[int],
    user_id: int,
    urgent: bool,
    recurring: bool = False,
) -> None:
    circle = await circles_service.get_circle(conn, circle_id)
    if circle is None:
        return
    created = await items_service.get_items_by_ids(conn, item_ids)
    # An urgent item gets the loud «Срочно» push below, never a second, ordinary one.
    plain = [i for i in created if not i["is_urgent"]]
    if plain:
        await _queue_new_items(conn, circle, plain, actor_id=user_id, recurring=recurring)
    items = [i for i in created if i["is_urgent"]] if urgent else []
    if not items:
        return
    await _notify_each(
        conn,
        await circles_service.active_member_ids(conn, circle_id),
        actor_id=user_id,
        kind="item_urgent",
        flag="urgent_items",
        title=f"Срочно · {circle['name']}",
        body_template="{name}: " + _titles(items),
        data={"type": "item_urgent", "circle_id": circle_id, "item_id": items[0]["id"]},
        tag=f"item_urgent:{circle_id}:{items[0]['id']}",
    )


# Tags (Android) / collapse ids (iOS) of the pushes that opening the shared list takes away.
SEEN_CLEARS = ("items_added:{circle_id}:%", "item_urgent:{circle_id}:%")


@events.subscribe(events.LIST_SEEN)
async def _on_list_seen(
    conn: aiomysql.Connection, *, circle_id: int, user_id: int, since: datetime | None, until: datetime
) -> None:
    """The person looked at the shared list: their «добавил(а)» pushes of this circle are no longer news.

    Queued ones (e.g. waiting for the morning) are dropped; for ones already shown, every
    phone of the person gets a silent push that removes them from the notification shade.
    """
    patterns = [p.format(circle_id=circle_id) for p in SEEN_CLEARS]
    await repo.skip_pending(conn, user_id, patterns[0], "seen in the app")
    if since is not None and not await repo.sent_since(conn, user_id, patterns, since):
        return
    await repo.enqueue(conn, [(user_id, "dismiss", "", "", {"type": "dismiss", "circle_id": circle_id})])


@events.subscribe(events.ITEMS_CLAIMED)
async def _on_items_claimed(conn: aiomysql.Connection, *, circle_id: int, item_ids: list[int], user_id: int) -> None:
    items = await items_service.get_items_by_ids(conn, item_ids)
    circle = await circles_service.get_circle(conn, circle_id)
    by_creator: dict[int, list[dict[str, Any]]] = {}
    for item in items:
        by_creator.setdefault(item["created_by"], []).append(item)
    for creator_id, own in by_creator.items():
        await _notify_each(
            conn,
            [creator_id],
            actor_id=user_id,
            kind="items_taken",
            flag="items_taken",
            title=circle["name"],
            body_template="{name} {verb} в работу: " + _titles(own),
            verb="взял",
            data={"type": "items_taken", "circle_id": circle_id},
        )


@events.subscribe(events.PURCHASE_COMPLETED)
async def _on_purchase(
    conn: aiomysql.Connection,
    *,
    circle_id: int,
    expense_id: int,
    user_id: int,
    item_ids: list[int],
    returned_ids: list[int],
) -> None:
    items = [i for i in await items_service.get_items_by_ids(conn, item_ids) if i["source"] == "request"]
    circle = await circles_service.get_circle(conn, circle_id)
    by_creator: dict[int, list[dict[str, Any]]] = {}
    for item in items:
        by_creator.setdefault(item["created_by"], []).append(item)
    for creator_id, own in by_creator.items():
        await _notify_each(
            conn,
            [creator_id],
            actor_id=user_id,
            kind="items_bought",
            flag="items_bought",
            title=circle["name"],
            body_template="{name} {verb}: " + _titles(own),
            verb="купил",
            data={"type": "items_bought", "circle_id": circle_id, "expense_id": expense_id},
        )


@events.subscribe(events.EXPENSE_ADDED)
async def _on_expense_added(
    conn: aiomysql.Connection,
    *,
    circle_id: int,
    expense_id: int,
    user_id: int,
    amount: Decimal,
    category_id: int | None = None,
) -> None:
    """Warn those who see reports when this month passes 80% / 100% of the budget or of a category limit."""
    circle = await circles_service.get_circle(conn, circle_id)
    if circle is None:
        return
    checks: list[tuple[str, Decimal, Decimal]] = []
    if circle["monthly_budget"]:
        checks.append(("Бюджет месяца", circle["monthly_budget"], await expenses_service.month_spent(conn, circle_id)))
    if category_id is not None:
        category = await items_service.get_category_row(conn, category_id)
        if category and category["monthly_limit"]:
            spent = await expenses_service.category_month_spent(conn, category_id)
            checks.append((f"«{category['name']}»", category["monthly_limit"], spent))
    for label, limit, after in checks:
        before = after - Decimal(amount)
        for share, what in ((Decimal(1), "превышен лимит"), (Decimal("0.8"), "потрачено 80%")):
            if before < limit * share <= after:
                await notify(
                    conn,
                    await circles_service.report_viewer_ids(conn, circle_id),
                    kind="budget",
                    title=circle["name"],
                    body=f"{label}: {what} — {after:.2f} из {limit:.2f} {circle['currency']}",
                    data={"type": "budget", "circle_id": circle_id},
                )
                break


@events.subscribe(events.JOIN_REQUESTED)
async def _on_join_requested(conn: aiomysql.Connection, *, circle_id: int, request_id: int, user_id: int) -> None:
    circle = await circles_service.get_circle(conn, circle_id)
    await _notify_each(
        conn,
        await circles_service.manager_ids(conn, circle_id),
        actor_id=user_id,
        kind="join_request",
        flag="join_requests",
        title=f"Заявка в «{circle['name']}»",
        body_template="{name} хочет вступить в круг",
        data={"type": "join_request", "circle_id": circle_id, "request_id": request_id},
    )


@events.subscribe(events.JOIN_DECIDED)
async def _on_join_decided(conn: aiomysql.Connection, *, circle_id: int, user_id: int, approved: bool) -> None:
    circle = await circles_service.get_circle(conn, circle_id)
    await notify(
        conn,
        [user_id],
        kind="join_decided",
        title=circle["name"],
        body="Вас приняли в круг" if approved else "Заявка на вступление отклонена",
        data={"type": "join_decided", "circle_id": circle_id, "approved": approved},
    )


# --- delivery (used by the worker) -------------------------------------------


async def deliver_batch(sender: PushSender) -> int:
    """Send one batch from the outbox. Returns how many notifications were processed."""
    settings = get_settings()
    async with db.transaction() as conn:
        batch = await repo.lease_batch(conn, settings.worker_batch_size, LEASE_SECONDS)
        tokens = await repo.tokens_for(conn, sorted({r["user_id"] for r in batch}))
    if not batch:
        return 0

    for row in batch:
        user_tokens = tokens.get(row["user_id"], [])
        if not user_tokens:
            async with db.transaction() as conn:
                await repo.finish(conn, row["id"], "skipped", "no devices")
            continue

        raw = row["data_json"]
        data = json.loads(raw) if isinstance(raw, str | bytes) else (raw or {})
        # FCM data values must be strings.
        payload = {k: str(v).lower() if isinstance(v, bool) else str(v) for k, v in data.items()}
        payload.setdefault("type", row["kind"])

        delivered = False
        retry_error: str | None = None
        invalid: list[str] = []
        for token in user_tokens:
            if row["kind"] == "dismiss":
                # Silent: the app removes this circle's notifications from the shade by their tags.
                result = await sender.send_data(token, payload)
            else:
                result = await sender.send(token, row["title"], row["body"], payload, tag=row.get("collapse_key"))
            if result.outcome == "ok":
                delivered = True
            elif result.outcome == "invalid_token":
                invalid.append(token)
            else:
                retry_error = result.error

        async with db.transaction() as conn:
            await repo.delete_tokens(conn, invalid)
            if delivered:
                await repo.finish(conn, row["id"], "sent")
            elif retry_error and row["attempts"] + 1 < MAX_ATTEMPTS:
                await repo.retry_later(conn, row["id"], 30 * 2 ** row["attempts"], retry_error)
            elif retry_error:
                await repo.finish(conn, row["id"], "failed", retry_error)
            else:
                await repo.finish(conn, row["id"], "skipped", "all device tokens invalid")
    return len(batch)
