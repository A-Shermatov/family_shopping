from datetime import timedelta
from typing import Any

import aiomysql
from pymysql.err import IntegrityError

from app.core import events
from app.core.config import get_settings
from app.core.db import db
from app.core.errors import BadRequest, Conflict, Forbidden, NotFound
from app.core.security import generate_invite_code, to_naive_utc, utcnow
from app.modules.circles import repository as repo
from app.modules.circles.deps import Membership
from app.modules.circles.schemas import CircleOut, InviteOut, JoinRequestOut, MemberOut
from app.modules.platform_admin.settings import get_setting
from app.modules.users import service as users_service

# --- public interface for other modules -------------------------------------

share_circle = repo.share_circle
get_circle = repo.get_circle
user_memberships = repo.user_memberships
membership_counts = repo.membership_counts
search_circles = repo.search_circles
lock_circle = repo.lock_circle


async def active_member_ids(conn: aiomysql.Connection, circle_id: int) -> list[int]:
    return await repo.active_member_ids(conn, circle_id)


async def members_joined(conn: aiomysql.Connection, circle_id: int) -> list[dict[str, Any]]:
    """Every current member with the moment they joined (used to split shared expenses)."""
    return await repo.members_joined(conn, circle_id)


async def report_viewer_ids(conn: aiomysql.Connection, circle_id: int) -> list[int]:
    return await repo.report_viewer_ids(conn, circle_id)


async def manager_ids(conn: aiomysql.Connection, circle_id: int) -> list[int]:
    return await repo.active_member_ids(conn, circle_id, roles=("owner", "admin"))


# --- circles -----------------------------------------------------------------


def _circle_out(row: dict[str, Any]) -> CircleOut:
    return CircleOut(
        id=row["id"],
        name=row["name"],
        kind=row["kind"],
        currency=row["currency"],
        role=row["role"],
        can_view_reports=row["role"] == "owner" or bool(row["can_view_reports"]),
        can_manage_requests=row["role"] in ("owner", "admin"),
        members_count=int(row["members_count"]),
        monthly_budget=row["monthly_budget"],
        track_balances=bool(row["track_balances"]),
        created_at=row["created_at"],
        new_count=int(row.get("new_count") or 0),
    )


async def create_circle(user_id: int, name: str, currency: str) -> CircleOut:
    async with db.transaction() as conn:
        limit = int(await get_setting(conn, "max_circles_per_user"))
        if await repo.count_user_circles(conn, user_id) >= limit:
            raise Conflict(f"Можно состоять максимум в {limit} кругах", code="circles_limit")
        circle_id = await repo.create_circle(conn, name, currency, user_id)
        await repo.add_member(conn, circle_id, user_id, "owner", can_view_reports=True)
    return await get_my_circle(user_id, circle_id)


PERSONAL_CATEGORIES = [
    ("Еда вне дома", "food", "#9A4A00"),
    ("Проезд", "bus", "#1F5FBF"),
    ("Такси", "car", "#7A5A00"),
    ("Кофе и перекусы", "coffee", "#6B4026"),
    ("Связь", "phone", "#4A3FC4"),
    ("Развлечения", "fun", "#A3245C"),
]


async def personal_circle(user_id: int, currency: str = "TJS", from_circle_id: int | None = None) -> CircleOut:
    """«Моё»: returns the user's personal circle, creating it on first use.

    from_circle_id turns an existing circle where the user is the only member
    (e.g. one they made by hand called «Личное») into the personal one.
    """
    async with db.transaction() as conn:
        existing = await repo.personal_circle_id(conn, user_id)
        if existing is not None:
            if from_circle_id is not None and from_circle_id != existing:
                raise Conflict("Личное пространство уже есть", code="personal_exists")
            return await _my_circle_in(conn, user_id, existing)
        if from_circle_id is not None:
            row = await repo.get_membership(conn, from_circle_id, user_id, for_update=True)
            if row is None or row["is_archived"] or row["role"] != "owner":
                raise NotFound("Круг не найден", code="circle_not_found")
            if len(await repo.members_joined(conn, from_circle_id)) != 1:
                raise Conflict("Личным можно сделать только круг, где вы одни", code="circle_has_members")
            await repo.update_circle(conn, from_circle_id, {"kind": "personal"})
            return await _my_circle_in(conn, user_id, from_circle_id)
        circle_id = await repo.create_circle(conn, "Моё", currency, user_id, kind="personal")
        await repo.add_member(conn, circle_id, user_id, "owner", can_view_reports=True)
        from app.modules.items import service as items_service  # local import: avoids a cycle

        category_ids: dict[str, int] = {}
        for i, (name, icon, color) in enumerate(PERSONAL_CATEGORIES):
            category_ids[name] = await items_service.create_category_row(
                conn, circle_id=circle_id, name=name, item_type="both", icon=icon, color=color, sort_order=i
            )
        # Quick buttons set in the admin panel («Дизайн» → «Тексты и прочее»).
        from app.modules.expenses import repository as expenses_repo
        from app.modules.ui import service as ui_service

        for i, q in enumerate(await ui_service.quick_defaults(conn)):
            await expenses_repo.insert_quick_button(
                conn,
                {
                    "circle_id": circle_id,
                    "user_id": user_id,
                    "title": q.title,
                    "amount": q.amount,
                    "category_id": category_ids.get(q.category) if q.category else None,
                    "sort_order": i,
                },
            )
        return await _my_circle_in(conn, user_id, circle_id)


async def _my_circle_in(conn: aiomysql.Connection, user_id: int, circle_id: int) -> CircleOut:
    for row in await repo.list_user_circles(conn, user_id):
        if row["id"] == circle_id:
            return _circle_out(row)
    raise NotFound("Круг не найден", code="circle_not_found")


def _no_people_in_personal(m: Membership) -> None:
    if m.is_personal:
        raise Conflict("В «Моё» нельзя приглашать — это только ваши расходы", code="personal_circle")


async def list_my_circles(user_id: int) -> list[CircleOut]:
    async with db.connection() as conn:
        rows = await repo.list_user_circles(conn, user_id)
    now = utcnow()
    return [_circle_out(r) for r in rows if r["blocked_until"] is None or r["blocked_until"] <= now]


async def get_my_circle(user_id: int, circle_id: int) -> CircleOut:
    for circle in await list_my_circles(user_id):
        if circle.id == circle_id:
            return circle
    raise NotFound("Круг не найден", code="circle_not_found")


async def update_circle(m: Membership, fields: dict[str, Any]) -> CircleOut:
    # name / currency / track_balances can't be cleared; the budget can (null = no budget).
    fields = {k: v for k, v in fields.items() if v is not None or k == "monthly_budget"}
    if "currency" in fields and fields["currency"] != m.currency:
        from app.modules.expenses import service as expenses_service  # local import: avoids a cycle

        async with db.connection() as conn:
            if await expenses_service.count_for_circle(conn, m.circle_id) > 0:
                raise Conflict("Валюту нельзя сменить, когда уже есть расходы", code="currency_locked")
    async with db.transaction() as conn:
        await repo.update_circle(conn, m.circle_id, fields)
    return await get_my_circle(m.user_id, m.circle_id)


async def archive_circle(m: Membership) -> None:
    async with db.transaction() as conn:
        await repo.update_circle(conn, m.circle_id, {"is_archived": True})


async def leave_circle(m: Membership) -> None:
    if m.is_owner:
        raise Conflict("Сначала передайте права владельца другому участнику", code="owner_cannot_leave")
    async with db.transaction() as conn:
        await repo.delete_member(conn, m.circle_id, m.user_id)
        await events.publish(conn, events.MEMBER_REMOVED, circle_id=m.circle_id, user_id=m.user_id, reason="left")


async def transfer_ownership(conn: aiomysql.Connection, circle_id: int, new_owner_id: int) -> None:
    """Make ``new_owner_id`` the owner; the previous owner stays as an admin. Used by the platform admin too."""
    circle = await repo.get_circle(conn, circle_id, for_update=True)
    if circle is None:
        raise NotFound("Круг не найден", code="circle_not_found")
    target = await repo.get_membership(conn, circle_id, new_owner_id, for_update=True)
    if target is None:
        raise NotFound("Участник не найден", code="member_not_found")
    if circle["owner_id"] == new_owner_id:
        return
    if await repo.get_membership(conn, circle_id, circle["owner_id"]) is not None:
        await repo.set_role(conn, circle_id, circle["owner_id"], "admin")
    await repo.set_role(conn, circle_id, new_owner_id, "owner")
    await repo.set_can_view_reports(conn, circle_id, new_owner_id, True)
    await repo.set_blocked(conn, circle_id, new_owner_id, None, None)
    await repo.update_circle(conn, circle_id, {"owner_id": new_owner_id})


async def transfer_my_ownership(m: Membership, new_owner_id: int) -> None:
    _no_people_in_personal(m)
    if new_owner_id == m.user_id:
        return
    async with db.transaction() as conn:
        target = await repo.get_membership(conn, m.circle_id, new_owner_id)
        if target is None:
            raise NotFound("Участник не найден", code="member_not_found")
        if target["blocked_until"] is not None and target["blocked_until"] > utcnow():
            raise Conflict("Нельзя передать права заблокированному участнику", code="member_blocked")
        await transfer_ownership(conn, m.circle_id, new_owner_id)


# --- members -----------------------------------------------------------------


async def list_members(m: Membership) -> list[MemberOut]:
    async with db.connection() as conn:
        rows = await repo.list_members(conn, m.circle_id)
        people = await users_service.people(conn, m.user_id, [r["user_id"] for r in rows])
    now = utcnow()
    result = []
    for r in rows:
        if r["user_id"] not in people:
            continue
        blocked = r["blocked_until"] is not None and r["blocked_until"] > now
        result.append(
            MemberOut(
                user=people[r["user_id"]],
                role=r["role"],
                can_view_reports=r["role"] == "owner" or bool(r["can_view_reports"]),
                is_blocked=blocked,
                blocked_until=r["blocked_until"] if blocked else None,
                # Only managers see why someone is blocked.
                blocked_reason=r["blocked_reason"] if blocked and m.is_manager else None,
                joined_at=r["joined_at"],
            )
        )
    return result


async def _target_member(conn: aiomysql.Connection, m: Membership, user_id: int) -> dict[str, Any]:
    target = await repo.get_membership(conn, m.circle_id, user_id, for_update=True)
    if target is None:
        raise NotFound("Участник не найден", code="member_not_found")
    if target["role"] == "owner":
        raise Forbidden("С владельцем круга так нельзя", code="target_is_owner")
    return target


async def set_reports_permission(m: Membership, user_id: int, value: bool) -> None:
    async with db.transaction() as conn:
        await _target_member(conn, m, user_id)
        await repo.set_can_view_reports(conn, m.circle_id, user_id, value)


async def set_role(m: Membership, user_id: int, role: str) -> None:
    async with db.transaction() as conn:
        await _target_member(conn, m, user_id)
        await repo.set_role(conn, m.circle_id, user_id, role)


async def block_member(m: Membership, user_id: int, until_raw: Any, reason: str | None) -> None:
    until = to_naive_utc(until_raw)
    if until <= utcnow():
        raise BadRequest("Дата окончания блокировки должна быть в будущем", code="block_until_in_past")
    async with db.transaction() as conn:
        await _target_member(conn, m, user_id)
        await repo.set_blocked(conn, m.circle_id, user_id, until, reason)
        await events.publish(conn, events.MEMBER_REMOVED, circle_id=m.circle_id, user_id=user_id, reason="blocked")


async def unblock_member(m: Membership, user_id: int) -> None:
    async with db.transaction() as conn:
        await _target_member(conn, m, user_id)
        await repo.set_blocked(conn, m.circle_id, user_id, None, None)


async def remove_member(m: Membership, user_id: int) -> None:
    async with db.transaction() as conn:
        await _target_member(conn, m, user_id)
        await repo.delete_member(conn, m.circle_id, user_id)
        await events.publish(conn, events.MEMBER_REMOVED, circle_id=m.circle_id, user_id=user_id, reason="removed")


# --- invites -----------------------------------------------------------------


def _invite_link(code: str) -> str:
    return f"{get_settings().public_app_url.rstrip('/')}/join/{code}"


async def _invites_out(conn: aiomysql.Connection, viewer_id: int, rows: list[dict[str, Any]]) -> list[InviteOut]:
    people = await users_service.people(conn, viewer_id, [r["created_by"] for r in rows])
    return [
        InviteOut(
            id=r["id"],
            code=r["code"],
            link=_invite_link(r["code"]),
            expires_at=r["expires_at"],
            max_uses=r["max_uses"],
            uses_count=r["uses_count"],
            created_by=people[r["created_by"]],
        )
        for r in rows
        if r["created_by"] in people
    ]


async def create_invite(m: Membership, expires_in_hours: int, max_uses: int | None) -> InviteOut:
    """Any member may invite; the owner or an admin approves the resulting join request."""
    _no_people_in_personal(m)
    expires_at = utcnow() + timedelta(hours=expires_in_hours)
    async with db.transaction() as conn:
        for _ in range(5):
            try:
                invite_id = await repo.create_invite(
                    conn,
                    circle_id=m.circle_id,
                    code=generate_invite_code(),
                    created_by=m.user_id,
                    expires_at=expires_at,
                    max_uses=max_uses,
                )
                break
            except IntegrityError as exc:
                if not (exc.args and exc.args[0] == 1062):
                    raise
        else:
            raise Conflict("Не удалось создать код, попробуйте ещё раз", code="invite_code_collision")
        row = await repo.get_invite(conn, invite_id)
        return (await _invites_out(conn, m.user_id, [row]))[0]


async def list_invites(m: Membership) -> list[InviteOut]:
    async with db.connection() as conn:
        rows = await repo.list_active_invites(conn, m.circle_id, None if m.is_manager else m.user_id)
        return await _invites_out(conn, m.user_id, rows)


async def revoke_invite(m: Membership, invite_id: int) -> None:
    async with db.transaction() as conn:
        invite = await repo.get_invite(conn, invite_id)
        if invite is None or invite["circle_id"] != m.circle_id:
            raise NotFound("Приглашение не найдено", code="invite_not_found")
        if invite["created_by"] != m.user_id and not m.is_manager:
            raise Forbidden("Можно отозвать только своё приглашение", code="invite_not_yours")
        await repo.revoke_invite(conn, invite_id)


# --- join requests -----------------------------------------------------------


async def _requests_out(conn: aiomysql.Connection, viewer_id: int, rows: list[dict[str, Any]]) -> list[JoinRequestOut]:
    people = await users_service.people(conn, viewer_id, [r["user_id"] for r in rows])
    return [
        JoinRequestOut(
            id=r["id"],
            circle_id=r["circle_id"],
            circle_name=r["circle_name"],
            user=people[r["user_id"]],
            status=r["status"],
            created_at=r["created_at"],
            decided_at=r["decided_at"],
        )
        for r in rows
        if r["user_id"] in people
    ]


async def join_by_code(user_id: int, code: str) -> JoinRequestOut:
    code = code.strip().upper()
    if len(code) == 6 and "-" not in code:
        code = f"{code[:3]}-{code[3:]}"
    async with db.transaction() as conn:
        invite = await repo.get_invite_by_code_for_update(conn, code)
        now = utcnow()
        if invite is None or invite["revoked_at"] is not None:
            raise NotFound("Код приглашения не найден", code="invite_not_found")
        if invite["expires_at"] <= now:
            raise Conflict("Срок действия приглашения истёк", code="invite_expired")
        if invite["max_uses"] is not None and invite["uses_count"] >= invite["max_uses"]:
            raise Conflict("Приглашение уже использовано", code="invite_used_up")
        circle = await repo.get_circle(conn, invite["circle_id"])
        if circle is not None and circle["kind"] == "personal":
            raise NotFound("Код приглашения не найден", code="invite_not_found")
        if circle is None or circle["is_archived"]:
            raise NotFound("Код приглашения не найден", code="invite_not_found")

        membership = await repo.get_membership(conn, circle["id"], user_id)
        if membership is not None:
            if membership["blocked_until"] is not None and membership["blocked_until"] > now:
                raise Forbidden("Владелец круга временно ограничил ваш доступ", code="member_blocked")
            raise Conflict("Вы уже состоите в этом круге", code="already_member")

        existing = await repo.get_pending_request(conn, circle["id"], user_id)
        if existing is not None:
            return (await _requests_out(conn, user_id, [existing]))[0]

        request_id = await repo.create_join_request(conn, circle["id"], user_id, invite["id"])
        await repo.increment_invite_use(conn, invite["id"])
        await events.publish(
            conn, events.JOIN_REQUESTED, circle_id=circle["id"], request_id=request_id, user_id=user_id
        )
        row = await repo.get_join_request(conn, request_id)
        return (await _requests_out(conn, user_id, [row]))[0]


async def list_join_requests(m: Membership, status: str) -> list[JoinRequestOut]:
    async with db.connection() as conn:
        rows = await repo.list_join_requests(conn, m.circle_id, status)
        return await _requests_out(conn, m.user_id, rows)


async def my_join_requests(user_id: int) -> list[JoinRequestOut]:
    async with db.connection() as conn:
        rows = await repo.list_user_join_requests(conn, user_id)
        return await _requests_out(conn, user_id, rows)


async def cancel_my_request(user_id: int, request_id: int) -> None:
    async with db.transaction() as conn:
        row = await repo.get_join_request(conn, request_id, for_update=True)
        if row is None or row["user_id"] != user_id:
            raise NotFound("Заявка не найдена", code="join_request_not_found")
        if row["status"] != "pending":
            raise Conflict("Заявка уже рассмотрена", code="join_request_decided")
        await repo.set_join_status(conn, request_id, "cancelled", None)


async def decide_join_request(m: Membership, request_id: int, approve: bool) -> JoinRequestOut:
    async with db.transaction() as conn:
        row = await repo.get_join_request(conn, request_id, for_update=True)
        if row is None or row["circle_id"] != m.circle_id:
            raise NotFound("Заявка не найдена", code="join_request_not_found")
        if row["status"] != "pending":
            raise Conflict("Заявка уже рассмотрена", code="join_request_decided")

        if approve:
            # Lock the circle row so two approvals can't both squeeze past the limit.
            await repo.get_circle(conn, m.circle_id, for_update=True)
            limit = int(await get_setting(conn, "max_circle_members"))
            if await repo.count_members(conn, m.circle_id) >= limit:
                raise Conflict(f"В круге уже максимум участников ({limit})", code="circle_members_limit")
            if await repo.count_user_circles(conn, row["user_id"]) >= int(
                await get_setting(conn, "max_circles_per_user")
            ):
                raise Conflict("Пользователь состоит в максимуме кругов", code="circles_limit")
            if await repo.get_membership(conn, m.circle_id, row["user_id"]) is None:
                await repo.add_member(conn, m.circle_id, row["user_id"], "member")

        await repo.set_join_status(conn, request_id, "approved" if approve else "rejected", m.user_id)
        await events.publish(conn, events.JOIN_DECIDED, circle_id=m.circle_id, user_id=row["user_id"], approved=approve)
        row = await repo.get_join_request(conn, request_id)
        return (await _requests_out(conn, m.user_id, [row]))[0]


# --- account deletion --------------------------------------------------------


async def remove_user_everywhere(conn: aiomysql.Connection, user_id: int) -> list[int]:
    """The user deletes their account: leave every circle.

    «Моё» and family circles where nobody else is left are deleted with everything in them.
    A family circle with other members goes to an admin (or the earliest member), and the
    shared list, purchases and debts stay there for the others.
    Returns the ids of deleted circles, so their receipt photos can be removed too.
    """
    deleted: list[int] = []
    for c in await repo.circles_of_user(conn, user_id):
        circle_id = c["id"]
        if c["kind"] == "personal":
            await repo.delete_circle(conn, circle_id)
            deleted.append(circle_id)
            continue
        if c["owner_id"] == user_id:
            heir = await repo.heir(conn, circle_id, user_id)
            if heir is None:
                await repo.delete_circle(conn, circle_id)
                deleted.append(circle_id)
                continue
            await transfer_ownership(conn, circle_id, heir)
        if c["is_member"]:
            await repo.delete_member(conn, circle_id, user_id)
            await events.publish(conn, events.MEMBER_REMOVED, circle_id=circle_id, user_id=user_id, reason="left")
    return deleted


# --- platform admin ----------------------------------------------------------


async def admin_set_archived(conn: aiomysql.Connection, circle_id: int, archived: bool) -> None:
    if await repo.get_circle(conn, circle_id) is None:
        raise NotFound("Круг не найден", code="circle_not_found")
    await repo.update_circle(conn, circle_id, {"is_archived": archived})


async def admin_delete_circle(conn: aiomysql.Connection, circle_id: int) -> None:
    if not await repo.delete_circle(conn, circle_id):
        raise NotFound("Круг не найден", code="circle_not_found")


async def admin_members(conn: aiomysql.Connection, admin_id: int, circle_id: int) -> list[dict[str, Any]]:
    rows = await repo.list_members(conn, circle_id)
    people = await users_service.people(conn, admin_id, [r["user_id"] for r in rows])
    return [{**r, "user": people[r["user_id"]].model_dump() if r["user_id"] in people else None} for r in rows]
