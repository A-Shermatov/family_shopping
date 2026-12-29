import logging
import secrets
from datetime import timedelta

import aiomysql

from app.core.config import get_settings
from app.core.db import db
from app.core.errors import BadRequest, Conflict, Forbidden, TooManyRequests, Unauthorized
from app.core.phone import mask_phone, normalize_phone
from app.core.security import (
    DUMMY_PASSWORD_HASH,
    create_access_token,
    generate_otp,
    hash_otp,
    hash_password,
    new_refresh_token,
    otp_matches,
    sha256_hex,
    utcnow,
    verify_password,
)
from app.modules.auth import repository as repo
from app.modules.auth.schemas import AuthConfigOut, RequestCodeOut, TokenPair
from app.modules.auth.sms import get_sms_sender
from app.modules.users import service as users_service

log = logging.getLogger("app.auth")

MAX_CODES_PER_HOUR = 5
REFRESH_RACE_GRACE_SECONDS = 10


class _WrongCode(Exception):
    def __init__(self, code_id: int) -> None:
        self.code_id = code_id


# --- one-time codes ----------------------------------------------------------


def auth_config() -> AuthConfigOut:
    settings = get_settings()
    return AuthConfigOut(phone_verification=settings.phone_verification, sms_available=settings.sms_available)


async def request_code(phone_raw: str, purpose: str, ip: str | None) -> RequestCodeOut:
    settings = get_settings()
    if not settings.sms_available:
        raise BadRequest(
            "SMS пока не подключены. Для восстановления пароля обратитесь к администратору.", code="sms_unavailable"
        )
    phone = normalize_phone(phone_raw)
    code: str | None = None

    async with db.transaction() as conn:
        user = await users_service.get_by_phone(conn, phone)
        if purpose == "register" and user is not None:
            raise Conflict("Этот номер уже зарегистрирован", code="phone_taken")

        last = await repo.last_code_created_at(conn, phone, purpose)
        now = utcnow()
        if last is not None:
            wait = settings.otp_resend_seconds - int((now - last).total_seconds())
            if wait > 0:
                raise TooManyRequests(
                    "Код уже отправлен, подождите", code="code_too_frequent", details={"retry_in": wait}
                )
        if await repo.codes_sent_last_hour(conn, phone) >= MAX_CODES_PER_HOUR:
            raise TooManyRequests("Слишком много запросов кода, попробуйте позже", code="code_limit")

        # For an unknown phone on password reset we answer exactly as for a known one,
        # so the endpoint can't be used to check which numbers are registered.
        if purpose == "register" or user is not None:
            code = generate_otp()
            await repo.insert_code(
                conn,
                phone=phone,
                purpose=purpose,
                code_hash=hash_otp(phone, code),
                expires_at=now + timedelta(minutes=settings.otp_ttl_minutes),
                ip=ip,
            )

    if code is not None:
        await get_sms_sender().send_code(phone, code)
    else:
        log.info("Password reset requested for unknown phone %s", mask_phone(phone))

    return RequestCodeOut(phone=phone, expires_in=settings.otp_ttl_minutes * 60, resend_in=settings.otp_resend_seconds)


async def _consume_code(conn: aiomysql.Connection, phone: str, purpose: str, code: str) -> None:
    row = await repo.latest_active_code_for_update(conn, phone, purpose)
    if row is None or row["expires_at"] < utcnow():
        raise BadRequest("Код истёк или не запрашивался", code="code_expired")
    if row["attempts"] >= get_settings().otp_max_attempts:
        raise BadRequest("Слишком много неверных попыток, запросите новый код", code="code_attempts_exceeded")
    if not otp_matches(phone, code, row["code_hash"]):
        raise _WrongCode(row["id"])
    await repo.consume_code(conn, row["id"])


async def _record_wrong_code(code_id: int) -> None:
    async with db.transaction() as conn:
        await repo.increment_attempts(conn, code_id)


# --- tokens ------------------------------------------------------------------


async def _issue_tokens(
    conn: aiomysql.Connection, user_id: int, token_version: int, device_info: str | None
) -> tuple[TokenPair, int]:
    settings = get_settings()
    access, expires_in = create_access_token(user_id, token_version)
    raw, token_hash = new_refresh_token()
    refresh_id = await repo.insert_refresh_token(
        conn,
        user_id=user_id,
        token_hash=token_hash,
        expires_at=utcnow() + timedelta(days=settings.jwt_refresh_ttl_days),
        device_info=device_info,
    )
    pair = TokenPair(access_token=access, refresh_token=raw, expires_in=expires_in, user_id=user_id)
    return pair, refresh_id


# --- flows -------------------------------------------------------------------


async def register(
    *,
    phone_raw: str,
    code: str | None,
    name: str,
    password: str,
    email: str | None,
    device_info: str | None,
    gender: str | None = None,
) -> TokenPair:
    phone = normalize_phone(phone_raw)
    verify = get_settings().phone_verification
    if verify and not code:
        raise BadRequest("Введите код из SMS", code="code_required")
    password_hash = hash_password(password)  # slow: do it outside the transaction
    try:
        async with db.transaction() as conn:
            if await users_service.get_by_phone(conn, phone) is not None:
                raise Conflict("Этот номер уже зарегистрирован", code="phone_taken")
            if verify:
                await _consume_code(conn, phone, "register", code or "")
            user_id = await users_service.create_user(
                conn,
                phone=phone,
                name=name,
                password_hash=password_hash,
                email=email.lower() if email else None,
                verified=verify,
                gender=gender,
            )
            pair, _ = await _issue_tokens(conn, user_id, 0, device_info)
            return pair
    except _WrongCode as exc:
        await _record_wrong_code(exc.code_id)
        raise BadRequest("Неверный код", code="code_invalid") from None


async def login(*, phone_raw: str, password: str, device_info: str | None) -> TokenPair:
    phone = normalize_phone(phone_raw)
    async with db.connection() as conn:
        user = await users_service.get_by_phone(conn, phone)
    if user is None:
        verify_password(password, DUMMY_PASSWORD_HASH)
        raise Unauthorized("Неверный номер или пароль", code="invalid_credentials")
    if not verify_password(password, user["password_hash"]):
        raise Unauthorized("Неверный номер или пароль", code="invalid_credentials")
    if user["is_blocked"]:
        raise Forbidden("Аккаунт заблокирован", code="account_blocked")
    async with db.transaction() as conn:
        pair, _ = await _issue_tokens(conn, user["id"], user["token_version"], device_info)
    return pair


async def refresh(raw_token: str, device_info: str | None = None) -> TokenPair:
    token_hash = sha256_hex(raw_token)
    outcome: str
    pair: TokenPair | None = None

    async with db.transaction() as conn:
        row = await repo.refresh_token_for_update(conn, token_hash)
        if row is None:
            outcome = "invalid"
        elif row["revoked_at"] is not None:
            age = (utcnow() - row["revoked_at"]).total_seconds()
            if age <= REFRESH_RACE_GRACE_SECONDS:
                # Two parallel refreshes from the same app: not an attack.
                outcome = "rotated"
            else:
                # A revoked token came back: it may have been stolen. End every session.
                await repo.revoke_all_for_user(conn, row["user_id"])
                await users_service.bump_token_version(conn, row["user_id"])
                outcome = "reused"
        elif row["expires_at"] < utcnow():
            outcome = "expired"
        else:
            user = await users_service.get_by_id(conn, row["user_id"])
            if user is None:
                outcome = "invalid"
            elif user["is_blocked"]:
                await repo.revoke_all_for_user(conn, user["id"])
                outcome = "blocked"
            else:
                pair, new_id = await _issue_tokens(conn, user["id"], user["token_version"], device_info)
                await repo.revoke_refresh_token(conn, row["id"], replaced_by=new_id)
                outcome = "ok"

    if outcome == "ok" and pair is not None:
        return pair
    if outcome == "blocked":
        raise Forbidden("Аккаунт заблокирован", code="account_blocked")
    if outcome == "rotated":
        raise Unauthorized("Токен уже обновлён", code="refresh_token_rotated")
    if outcome == "reused":
        raise Unauthorized("Сессия завершена из соображений безопасности", code="refresh_token_reused")
    if outcome == "expired":
        raise Unauthorized("Сессия истекла, войдите снова", code="refresh_token_expired")
    raise Unauthorized("Недействительный токен", code="refresh_token_invalid")


async def logout(raw_token: str) -> None:
    async with db.transaction() as conn:
        row = await repo.refresh_token_for_update(conn, sha256_hex(raw_token))
        if row is not None:
            await repo.revoke_refresh_token(conn, row["id"])


async def logout_all(conn: aiomysql.Connection, user_id: int) -> None:
    """End every session of the user (also used by the platform admin)."""
    await repo.revoke_all_for_user(conn, user_id)
    await users_service.bump_token_version(conn, user_id)


async def logout_everywhere(user_id: int) -> None:
    async with db.transaction() as conn:
        await logout_all(conn, user_id)


async def change_password(user_id: int, old_password: str, new_password: str, device_info: str | None) -> TokenPair:
    async with db.connection() as conn:
        user = await users_service.get_by_id(conn, user_id)
    if user is None or not verify_password(old_password, user["password_hash"]):
        raise BadRequest("Текущий пароль неверный", code="wrong_password")
    new_hash = hash_password(new_password)
    async with db.transaction() as conn:
        await users_service.set_password_hash(conn, user_id, new_hash)
        await logout_all(conn, user_id)
        user = await users_service.get_by_id(conn, user_id)
        pair, _ = await _issue_tokens(conn, user_id, user["token_version"], device_info)
    return pair


async def reset_password(*, phone_raw: str, code: str, new_password: str) -> None:
    phone = normalize_phone(phone_raw)
    new_hash = hash_password(new_password)
    try:
        async with db.transaction() as conn:
            user = await users_service.get_by_phone(conn, phone)
            if user is None:
                raise BadRequest("Код истёк или не запрашивался", code="code_expired")
            await _consume_code(conn, phone, "reset_password", code)
            await users_service.set_password_hash(conn, user["id"], new_hash)
            await logout_all(conn, user["id"])
    except _WrongCode as exc:
        await _record_wrong_code(exc.code_id)
        raise BadRequest("Неверный код", code="code_invalid") from None


TEMP_PASSWORD_ALPHABET = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"


async def set_temporary_password(conn: aiomysql.Connection, user_id: int) -> str:
    """Platform admin: issue a one-off password to hand over to the user (no SMS needed).

    All sessions end; the user signs in with it and changes it in the profile.
    """
    password = "".join(secrets.choice(TEMP_PASSWORD_ALPHABET) for _ in range(10))
    await users_service.set_password_hash(conn, user_id, hash_password(password))
    await logout_all(conn, user_id)
    return password


async def force_password_reset(conn: aiomysql.Connection, user_id: int) -> None:
    """Platform admin: make the current password unusable and end all sessions.

    The user then sets a new password through the SMS reset flow.
    """
    await users_service.set_password_hash(conn, user_id, hash_password(new_refresh_token()[0]))
    await logout_all(conn, user_id)


async def delete_account(user_id: int, password: str) -> None:
    """«Удалить аккаунт»: the password confirms it, then everything personal goes at once.

    «Моё» and circles where the user was alone are deleted with their receipt photos.
    Family circles keep the shared list and purchases, shown as «Удалённый пользователь».
    """
    from app.modules.circles import service as circles_service  # local imports: avoid import cycles
    from app.modules.expenses import service as expenses_service

    async with db.connection() as conn:
        user = await users_service.get_by_id(conn, user_id)
    if user is None or not verify_password(password, user["password_hash"]):
        raise BadRequest("Пароль неверный", code="wrong_password")
    async with db.transaction() as conn:
        deleted_circles = await circles_service.remove_user_everywhere(conn, user_id)
        await users_service.wipe_account(conn, user_id)
    expenses_service.remove_circle_receipts(deleted_circles)
    log.info("Account %s deleted (%d circles removed)", user_id, len(deleted_circles))
