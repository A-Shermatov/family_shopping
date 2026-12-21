"""Super-admin operations. Every change is written to the append-only audit log
in the same transaction as the change itself."""

import json
from datetime import timedelta
from typing import Any

from app.core.db import db
from app.core.errors import Conflict, NotFound
from app.core.security import utcnow
from app.modules.auth import service as auth_service
from app.modules.circles import service as circles_service
from app.modules.expenses import service as expenses_service
from app.modules.items import service as items_service
from app.modules.notifications import service as notifications_service
from app.modules.platform_admin import repository as repo
from app.modules.platform_admin import settings as settings_store
from app.modules.platform_admin.schemas import (
    AdminCircleOut,
    AdminMembership,
    AdminUserDetail,
    AdminUserOut,
    AuditOut,
    CurrencyTotal,
    DayCount,
    PlatformStats,
)
from app.modules.ui import service as ui_service
from app.modules.ui.schemas import UiBody, UiMeta, UiVersionOut
from app.modules.users import service as users_service


class AdminContext:
    def __init__(self, admin_id: int, ip: str | None) -> None:
        self.admin_id = admin_id
        self.ip = ip


async def _audit(
    conn: Any, ctx: AdminContext, action: str, target_type: str, target_id: int | None, **payload: Any
) -> None:
    await repo.write_audit(
        conn,
        admin_id=ctx.admin_id,
        action=action,
        target_type=target_type,
        target_id=target_id,
        payload=payload or None,
        ip=ctx.ip,
    )


# --- dashboard ---------------------------------------------------------------


async def stats(days: int) -> PlatformStats:
    since = utcnow() - timedelta(days=days)
    async with db.connection() as conn:
        base = await repo.stats(conn, since)
        money = await repo.expenses_by_currency(conn, since)
        registrations = await repo.registrations_by_day(conn, since)
    return PlatformStats(
        period_days=days,
        **{k: int(v or 0) for k, v in base.items()},
        expenses_by_currency=[CurrencyTotal(**r) for r in money],
        registrations=[DayCount(**r) for r in registrations],
    )


# --- users -------------------------------------------------------------------


async def list_users(q: str | None, status: str | None, limit: int, offset: int) -> tuple[list[AdminUserOut], int]:
    async with db.connection() as conn:
        rows, total = await users_service.search_users(conn, q=q, status=status, limit=limit, offset=offset)
        counts = await circles_service.membership_counts(conn, [r["id"] for r in rows])
    return [AdminUserOut(**r, circles_count=counts.get(r["id"], 0)) for r in rows], total


async def get_user(user_id: int) -> AdminUserDetail:
    async with db.connection() as conn:
        user = await users_service.get_by_id(conn, user_id)
        if user is None:
            raise NotFound("Пользователь не найден", code="user_not_found")
        memberships = await circles_service.user_memberships(conn, user_id)
    fields = {k: user[k] for k in AdminUserOut.model_fields if k in user}
    return AdminUserDetail(
        **fields,
        circles_count=len(memberships),
        circles=[
            AdminMembership(
                circle_id=m["id"],
                name=m["name"],
                is_archived=bool(m["is_archived"]),
                role=m["role"],
                can_view_reports=bool(m["can_view_reports"]),
                blocked_until=m["blocked_until"],
            )
            for m in memberships
        ],
    )


async def _existing_user(conn: Any, user_id: int) -> dict[str, Any]:
    user = await users_service.get_by_id(conn, user_id, for_update=True)
    if user is None:
        raise NotFound("Пользователь не найден", code="user_not_found")
    return user


async def block_user(ctx: AdminContext, user_id: int, reason: str | None) -> None:
    if user_id == ctx.admin_id:
        raise Conflict("Нельзя заблокировать себя", code="cannot_block_self")
    async with db.transaction() as conn:
        await _existing_user(conn, user_id)
        await users_service.set_blocked(conn, user_id, True, reason)
        await auth_service.logout_all(conn, user_id)
        await _audit(conn, ctx, "user.block", "user", user_id, reason=reason)


async def unblock_user(ctx: AdminContext, user_id: int) -> None:
    async with db.transaction() as conn:
        await _existing_user(conn, user_id)
        await users_service.set_blocked(conn, user_id, False, None)
        await _audit(conn, ctx, "user.unblock", "user", user_id)


async def reset_sessions(ctx: AdminContext, user_id: int) -> None:
    async with db.transaction() as conn:
        await _existing_user(conn, user_id)
        await auth_service.logout_all(conn, user_id)
        await _audit(conn, ctx, "user.reset_sessions", "user", user_id)


async def reset_password(ctx: AdminContext, user_id: int) -> None:
    async with db.transaction() as conn:
        await _existing_user(conn, user_id)
        await auth_service.force_password_reset(conn, user_id)
        await _audit(conn, ctx, "user.reset_password", "user", user_id)


async def temporary_password(ctx: AdminContext, user_id: int) -> str:
    """Without SMS this is how a user who forgot the password gets back in."""
    async with db.transaction() as conn:
        await _existing_user(conn, user_id)
        password = await auth_service.set_temporary_password(conn, user_id)
        # The password itself is never written to the audit log.
        await _audit(conn, ctx, "user.temporary_password", "user", user_id)
    return password


async def set_platform_admin(ctx: AdminContext, user_id: int, value: bool) -> None:
    if user_id == ctx.admin_id and not value:
        raise Conflict("Нельзя снять права администратора с себя", code="cannot_demote_self")
    async with db.transaction() as conn:
        await _existing_user(conn, user_id)
        await users_service.set_platform_admin(conn, user_id, value)
        await _audit(conn, ctx, "user.set_platform_admin", "user", user_id, value=value)


# --- circles -----------------------------------------------------------------


async def list_circles(
    q: str | None, archived: bool | None, limit: int, offset: int
) -> tuple[list[AdminCircleOut], int]:
    async with db.connection() as conn:
        rows, total = await circles_service.search_circles(conn, q=q, archived=archived, limit=limit, offset=offset)
    return [AdminCircleOut(**r) for r in rows], total


async def circle_members(ctx: AdminContext, circle_id: int) -> list[dict[str, Any]]:
    async with db.connection() as conn:
        if await circles_service.get_circle(conn, circle_id) is None:
            raise NotFound("Круг не найден", code="circle_not_found")
        return await circles_service.admin_members(conn, ctx.admin_id, circle_id)


async def transfer_owner(ctx: AdminContext, circle_id: int, user_id: int) -> None:
    async with db.transaction() as conn:
        await circles_service.transfer_ownership(conn, circle_id, user_id)
        await _audit(conn, ctx, "circle.transfer_owner", "circle", circle_id, new_owner_id=user_id)


async def set_circle_archived(ctx: AdminContext, circle_id: int, archived: bool) -> None:
    async with db.transaction() as conn:
        await circles_service.admin_set_archived(conn, circle_id, archived)
        await _audit(conn, ctx, "circle.archive" if archived else "circle.unarchive", "circle", circle_id)


async def delete_circle(ctx: AdminContext, circle_id: int) -> None:
    async with db.transaction() as conn:
        circle = await circles_service.get_circle(conn, circle_id)
        if circle is None:
            raise NotFound("Круг не найден", code="circle_not_found")
        await circles_service.admin_delete_circle(conn, circle_id)
        await _audit(conn, ctx, "circle.delete", "circle", circle_id, name=circle["name"])


# --- moderation --------------------------------------------------------------


async def list_global_categories() -> list[dict[str, Any]]:
    async with db.connection() as conn:
        return await items_service.category_rows(conn, None)


async def create_global_category(ctx: AdminContext, data: dict[str, Any]) -> dict[str, Any]:
    async with db.transaction() as conn:
        category_id = await items_service.create_category_row(conn, circle_id=None, **data)
        await _audit(conn, ctx, "category.create", "category", category_id, **data)
        return await items_service.get_category_row(conn, category_id)


async def update_global_category(ctx: AdminContext, category_id: int, fields: dict[str, Any]) -> dict[str, Any]:
    async with db.transaction() as conn:
        row = await items_service.get_category_row(conn, category_id)
        if row is None or row["circle_id"] is not None:
            raise NotFound("Категория не найдена", code="category_not_found")
        await items_service.update_category_row(conn, category_id, fields)
        await _audit(conn, ctx, "category.update", "category", category_id, **fields)
        return await items_service.get_category_row(conn, category_id)


async def delete_item(ctx: AdminContext, item_id: int) -> None:
    async with db.transaction() as conn:
        await items_service.admin_delete_item(conn, item_id)
        await _audit(conn, ctx, "item.delete", "item", item_id)


async def delete_expense(ctx: AdminContext, expense_id: int) -> None:
    async with db.transaction() as conn:
        await expenses_service.admin_delete_expense(conn, expense_id)
        await _audit(conn, ctx, "expense.delete", "expense", expense_id)


async def delete_receipt(ctx: AdminContext, expense_id: int) -> None:
    async with db.transaction() as conn:
        await expenses_service.admin_delete_receipt(conn, expense_id)
        await _audit(conn, ctx, "receipt.delete", "expense", expense_id)


# --- settings and broadcasts -------------------------------------------------


async def get_settings() -> dict[str, Any]:
    async with db.connection() as conn:
        return await settings_store.all_settings(conn)


async def update_settings(ctx: AdminContext, fields: dict[str, Any]) -> dict[str, Any]:
    async with db.transaction() as conn:
        for key, value in fields.items():
            await settings_store.set_setting(conn, key, value, ctx.admin_id)
        await _audit(conn, ctx, "settings.update", "settings", None, **fields)
        return await settings_store.all_settings(conn)


async def broadcast(ctx: AdminContext, title: str, body: str, segment: str) -> int:
    async with db.transaction() as conn:
        user_ids = await users_service.active_user_ids(conn, admins_only=segment == "admins")
        await notifications_service.notify(
            conn, user_ids, kind="broadcast", title=title, body=body, data={"type": "broadcast"}
        )
        await _audit(conn, ctx, "broadcast.send", "broadcast", None, title=title, segment=segment, count=len(user_ids))
    return len(user_ids)


async def audit_log(target_type: str | None, limit: int, offset: int) -> tuple[list[AuditOut], int]:
    async with db.connection() as conn:
        rows, total = await repo.list_audit(conn, target_type=target_type, limit=limit, offset=offset)
    result = []
    for r in rows:
        payload = r.pop("payload_json")
        result.append(AuditOut(**r, payload=json.loads(payload) if isinstance(payload, str | bytes) else payload))
    return result, total


# --- app design (backend-driven UI) -------------------------------------------


def ui_meta() -> UiMeta:
    return ui_service.meta()


async def ui_preview_bundle() -> dict[str, Any]:
    return await ui_service.preview_bundle()


async def ui_versions() -> list[UiVersionOut]:
    async with db.connection() as conn:
        return await ui_service.list_versions(conn)


async def ui_version(version_id: int) -> UiVersionOut:
    async with db.connection() as conn:
        return await ui_service.get_version(conn, version_id)


async def ui_create_draft(ctx: AdminContext, body: UiBody, note: str | None) -> UiVersionOut:
    async with db.transaction() as conn:
        version_id = await ui_service.create_draft(conn, body, note, ctx.admin_id)
        await _audit(conn, ctx, "ui.draft_create", "ui_version", version_id)
        result = await ui_service.get_version(conn, version_id)
    result.delivered = await ui_service.announce_draft()
    return result


async def ui_update_draft(ctx: AdminContext, version_id: int, body: UiBody, note: str | None) -> UiVersionOut:
    async with db.transaction() as conn:
        await ui_service.update_draft(conn, version_id, body, note)
        await _audit(conn, ctx, "ui.draft_update", "ui_version", version_id)
        result = await ui_service.get_version(conn, version_id)
    result.delivered = await ui_service.announce_draft()
    return result


async def ui_delete_draft(ctx: AdminContext, version_id: int) -> None:
    async with db.transaction() as conn:
        await ui_service.delete_draft(conn, version_id)
        await _audit(conn, ctx, "ui.draft_delete", "ui_version", version_id)


async def ui_publish(ctx: AdminContext, version_id: int) -> UiVersionOut:
    async with db.transaction() as conn:
        published_id, revision, rollback = await ui_service.publish(conn, version_id, ctx.admin_id)
        action = "ui.rollback" if rollback else "ui.publish"
        await _audit(conn, ctx, action, "ui_version", published_id, revision=revision, source_version=version_id)
        result = await ui_service.get_version(conn, published_id)
    result.delivered = await ui_service.announce_published(revision)
    return result


async def ui_upload_image(ctx: AdminContext, file: Any) -> Any:
    data = await file.read(ui_service.MAX_IMAGE_BYTES + 1)
    result = await ui_service.save_image(data, ctx.admin_id)
    async with db.transaction() as conn:
        await _audit(conn, ctx, "ui.image_upload", "ui_image", None, key=result.key, size=len(data))
    return result


async def ui_stats(days: int) -> Any:
    return await ui_service.stats(days)
