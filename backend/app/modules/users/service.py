"""Public interface of the users module. Other modules call these functions, never the repository."""

from typing import Any

import aiomysql
from pymysql.err import IntegrityError

from app.core.db import db
from app.core.errors import Conflict, NotFound
from app.modules.users import repository as repo
from app.modules.users.schemas import PersonRef

# --- used by auth ------------------------------------------------------------

get_by_id = repo.get_by_id
get_by_phone = repo.get_by_phone
set_password_hash = repo.set_password_hash
bump_token_version = repo.bump_token_version
touch_last_seen = repo.touch_last_seen
wipe_account = repo.wipe_account


async def create_user(
    conn: aiomysql.Connection,
    *,
    phone: str,
    name: str,
    password_hash: str,
    email: str | None,
    verified: bool = True,
    gender: str | None = None,
) -> int:
    try:
        return await repo.create(
            conn, phone=phone, name=name, password_hash=password_hash, email=email, verified=verified, gender=gender
        )
    except IntegrityError as exc:
        if exc.args and exc.args[0] == 1062:
            if "uq_users_email" in str(exc):
                raise Conflict("Этот email уже используется", code="email_taken") from exc
            raise Conflict("Этот номер уже зарегистрирован", code="phone_taken") from exc
        raise


# --- display names (aliases) -------------------------------------------------


async def people(conn: aiomysql.Connection, viewer_id: int, user_ids: list[int]) -> dict[int, PersonRef]:
    """Users as the viewer sees them: alias if the viewer set one, else the profile name."""
    ids = sorted({uid for uid in user_ids if uid is not None})
    if not ids:
        return {}
    rows = await repo.get_many(conn, ids)
    aliases = await repo.get_aliases(conn, viewer_id, ids)
    result: dict[int, PersonRef] = {}
    for row in rows:
        alias = aliases.get(row["id"])
        display = "Вы" if row["id"] == viewer_id else alias or row["name"]
        result[row["id"]] = PersonRef(
            id=row["id"],
            display_name=display,
            name=row["name"],
            alias=alias,
            avatar_url=row["avatar_url"],
            gender=row.get("gender"),
        )
    return result


async def display_name(conn: aiomysql.Connection, viewer_id: int, user_id: int) -> str:
    found = await people(conn, viewer_id, [user_id])
    return found[user_id].display_name if user_id in found else "Участник"


async def name_and_gender(conn: aiomysql.Connection, viewer_id: int, user_id: int) -> tuple[str, str | None]:
    """How the viewer sees the user, and the user's gender for «добавил» / «добавила»."""
    found = await people(conn, viewer_id, [user_id])
    if user_id not in found:
        return "Участник", None
    return found[user_id].display_name, found[user_id].gender


# --- profile endpoints -------------------------------------------------------


async def get_me(user_id: int) -> dict[str, Any]:
    async with db.connection() as conn:
        user = await repo.get_by_id(conn, user_id)
    if user is None:
        raise NotFound("Пользователь не найден")
    return user


async def update_me(user_id: int, fields: dict[str, Any]) -> dict[str, Any]:
    # name and theme can't be cleared; email, avatar_url and gender can (null / "").
    fields = {k: v for k, v in fields.items() if v is not None or k in ("email", "avatar_url", "gender")}
    if "email" in fields and not fields["email"]:
        fields["email"] = None
    if fields.get("email"):
        fields["email"] = fields["email"].lower()
    try:
        async with db.transaction() as conn:
            await repo.update_profile(conn, user_id, fields)
    except IntegrityError as exc:
        if exc.args and exc.args[0] == 1062:
            raise Conflict("Этот email уже используется", code="email_taken") from exc
        raise
    return await get_me(user_id)


async def set_alias(owner_id: int, target_id: int, alias: str) -> None:
    from app.modules.circles import service as circles_service  # local import: avoids an import cycle

    if owner_id == target_id:
        raise Conflict("Нельзя задать подпись самому себе", code="alias_self")
    async with db.transaction() as conn:
        if not await circles_service.share_circle(conn, owner_id, target_id):
            raise NotFound("Пользователь не найден")
        await repo.upsert_alias(conn, owner_id, target_id, alias)


async def delete_alias(owner_id: int, target_id: int) -> None:
    async with db.transaction() as conn:
        await repo.delete_alias(conn, owner_id, target_id)


async def get_notification_settings(user_id: int) -> dict[str, bool]:
    async with db.transaction() as conn:
        return await repo.get_notification_settings(conn, user_id)


async def update_notification_settings(user_id: int, fields: dict[str, bool]) -> dict[str, bool]:
    async with db.transaction() as conn:
        await repo.update_notification_settings(conn, user_id, fields)
        return await repo.get_notification_settings(conn, user_id)


async def recipients_with_flag(conn: aiomysql.Connection, user_ids: list[int], flag: str) -> list[int]:
    return await repo.users_with_flag(conn, user_ids, flag)


# --- platform admin ----------------------------------------------------------

search_users = repo.search
set_blocked = repo.set_blocked
set_platform_admin = repo.set_platform_admin
active_user_ids = repo.active_user_ids
