from dataclasses import dataclass
from typing import Annotated

from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.db import db
from app.core.errors import Forbidden, Unauthorized
from app.core.security import decode_access_token
from app.modules.users import service as users_service

bearer = HTTPBearer(auto_error=False)


@dataclass(frozen=True, slots=True)
class CurrentUser:
    id: int
    name: str
    phone: str
    is_platform_admin: bool


async def get_current_user(
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
) -> CurrentUser:
    """Validates the access token and re-checks the account on every request.

    A blocked account or a "log out everywhere" (token_version bump) takes effect
    immediately, without waiting for the access token to expire.
    """
    if creds is None:
        raise Unauthorized("Требуется вход", code="not_authenticated")
    return await authenticate(creds.credentials)


async def authenticate(token: str) -> CurrentUser:
    """Checks an access token (also used by the WebSocket, which has no Authorization header)."""
    payload = decode_access_token(token)
    try:
        user_id = int(payload["sub"])
    except (KeyError, ValueError) as exc:
        raise Unauthorized("Invalid access token", code="token_invalid") from exc

    async with db.connection() as conn:
        user = await users_service.get_by_id(conn, user_id)
        if user is None or user["token_version"] != payload.get("tv"):
            raise Unauthorized("Сессия завершена, войдите снова", code="session_revoked")
        if user["is_blocked"]:
            raise Forbidden("Аккаунт заблокирован", code="account_blocked")
        await users_service.touch_last_seen(conn, user_id)

    return CurrentUser(
        id=user["id"], name=user["name"], phone=user["phone"], is_platform_admin=bool(user["is_platform_admin"])
    )


async def require_platform_admin(user: Annotated[CurrentUser, Depends(get_current_user)]) -> CurrentUser:
    if not user.is_platform_admin:
        raise Forbidden("Нужны права администратора платформы", code="platform_admin_required")
    return user
