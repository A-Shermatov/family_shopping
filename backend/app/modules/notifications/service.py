"""Push notifications: device registration, the outbox, and reactions to domain events.

Notifications are written to ``notification_outbox`` inside the same transaction
as the change that caused them, so a rolled-back action never sends a push.
The worker (``python -m app.worker``) delivers them.
"""

import json
import logging
from decimal import Decimal
from typing import Any

import aiomysql

from app.core import events
from app.core.config import get_settings
from app.core.db import db
from app.modules.circles import service as circles_service
from app.modules.expenses import service as expenses_service
from app.modules.items import service as items_service
from app.modules.notifications import repository as repo
from app.modules.notifications.push import PushSender
from app.modules.users import service as users_service

log = logging.getLogger("app.notifications")

MAX_ATTEMPTS = 6
LEASE_SECONDS = 120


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
) -> None:
    """Queue a message whose text names the actor as each recipient sees them (their alias)."""
    recipients = await users_service.recipients_with_flag(conn, sorted(set(user_ids) - {actor_id}), flag)
    rows = []
    for uid in recipients:
        name = await users_service.display_name(conn, uid, actor_id)
        rows.append((uid, kind, title, body_template.format(name=name), data))
    await repo.enqueue(conn, rows)


def _titles(items: list[dict[str, Any]], limit: int = 4) -> str:
    names = [i["title"] for i in items[:limit]]
    rest = len(items) - limit
    return ", ".join(names) + (f" и ещё {rest}" if rest > 0 else "")


# --- event handlers ----------------------------------------------------------


@events.subscribe(events.ITEMS_CREATED)
async def _on_items_created(
    conn: aiomysql.Connection, *, circle_id: int, item_ids: list[int], user_id: int, urgent: bool
) -> None:
    if not urgent:
        return
    circle = await circles_service.get_circle(conn, circle_id)
    items = [i for i in await items_service.get_items_by_ids(conn, item_ids) if i["is_urgent"]]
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
    )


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
            body_template="{name} взял(а) в работу: " + _titles(own),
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
            body_template="{name} купил(а): " + _titles(own),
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
            result = await sender.send(token, row["title"], row["body"], payload)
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
