"""Integration tests against a real MySQL 8 database.

Run with the database from docker compose (``make test``) or any MySQL where
the migrations are applied. Every test starts from empty tables (seed data —
global categories and platform settings — is kept).
"""

import itertools
import os
from collections.abc import AsyncIterator
from typing import Any

os.environ.setdefault("APP_ENV", "test")
os.environ.setdefault("JWT_SECRET", "test-secret-test-secret-test-secret")
os.environ.setdefault("SMS_PROVIDER", "console")
os.environ.setdefault("PUSH_PROVIDER", "log")
os.environ.setdefault("OTP_RESEND_SECONDS", "0")
os.environ.setdefault("RECEIPTS_DIR", "/tmp/family-shopping-test-receipts")

import httpx
import pytest
import pytest_asyncio
from asgi_lifespan import LifespanManager

from app.core.db import db, execute
from app.main import app
from app.modules.auth.sms import console_sender
from app.modules.ui import service as ui_service

TABLES_TO_CLEAN = [
    "ui_versions",
    "ui_images",
    "ui_block_stats",
    "incomes",
    "income_sources",
    "quick_buttons",
    "circle_changes",
    "circle_seen",
    "recurring_items",
    "settlements",
    "notification_outbox",
    "device_tokens",
    "expense_items",
    "expenses",
    "items",
    "circle_join_requests",
    "circle_invites",
    "circle_members",
    "circles",
    "refresh_tokens",
    "phone_codes",
    "user_aliases",
    "user_notification_settings",
    "admin_audit_logs",
    "users",
]

_phone_seq = itertools.count(1)


def pytest_collection_modifyitems(items: list[pytest.Item]) -> None:
    # One event loop for the whole run: the DB pool and the app live in it.
    marker = pytest.mark.asyncio(loop_scope="session")
    for item in items:
        if pytest_asyncio.is_async_test(item):
            item.add_marker(marker, append=False)


@pytest_asyncio.fixture(scope="session", loop_scope="session")
async def client() -> AsyncIterator[httpx.AsyncClient]:
    async with LifespanManager(app):
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url="http://test/api/v1") as c:
            yield c


@pytest.fixture(autouse=True)
async def clean_db(client: httpx.AsyncClient) -> AsyncIterator[None]:
    async with db.connection() as conn:
        await execute(conn, "SET FOREIGN_KEY_CHECKS = 0")
        for table in TABLES_TO_CLEAN:
            # TRUNCATE does not fire the audit log's DELETE trigger.
            await execute(conn, f"TRUNCATE TABLE {table}")
        await execute(conn, "DELETE FROM categories WHERE circle_id IS NOT NULL")
        await execute(conn, "DELETE FROM platform_settings")  # back to the defaults in code
        await execute(conn, "SET FOREIGN_KEY_CHECKS = 1")
    ui_service.forget_cache()
    yield


def new_phone() -> str:
    """A fresh valid Tajik mobile number for every call."""
    return f"+99293{next(_phone_seq):07d}"


class User:
    def __init__(self, client: httpx.AsyncClient, user_id: int, phone: str, password: str, tokens: dict) -> None:
        self.client = client
        self.id = user_id
        self.phone = phone
        self.password = password
        self.tokens = tokens

    @property
    def headers(self) -> dict[str, str]:
        return {"Authorization": f"Bearer {self.tokens['access_token']}"}

    async def get(self, url: str, **kw: Any) -> httpx.Response:
        return await self.client.get(url, headers=self.headers, **kw)

    async def post(self, url: str, json: Any = None, **kw: Any) -> httpx.Response:
        return await self.client.post(url, json=json, headers=self.headers, **kw)

    async def patch(self, url: str, json: Any = None) -> httpx.Response:
        return await self.client.patch(url, json=json, headers=self.headers)

    async def put(self, url: str, json: Any = None, **kw: Any) -> httpx.Response:
        return await self.client.put(url, json=json, headers=self.headers, **kw)

    async def delete(self, url: str) -> httpx.Response:
        return await self.client.delete(url, headers=self.headers)


async def register(client: httpx.AsyncClient, name: str = "Тест", phone: str | None = None) -> User:
    phone = phone or new_phone()
    password = "secret-pass-123"
    r = await client.post("/auth/request-code", json={"phone": phone, "purpose": "register"})
    assert r.status_code == 202, r.text
    code = console_sender().sent[phone]
    r = await client.post("/auth/register", json={"phone": phone, "code": code, "name": name, "password": password})
    assert r.status_code == 201, r.text
    tokens = r.json()
    return User(client, tokens["user_id"], phone, password, tokens)


@pytest.fixture
async def make_user(client: httpx.AsyncClient):
    async def _make(name: str = "Тест") -> User:
        return await register(client, name)

    return _make


async def make_platform_admin(user: User) -> None:
    async with db.connection() as conn:
        await execute(conn, "UPDATE users SET is_platform_admin = TRUE WHERE id = %s", (user.id,))


async def circle_with_members(owner: User, *members: User, name: str = "Семья") -> int:
    """Owner creates a circle; each member joins by invite and the owner approves."""
    r = await owner.post("/circles", json={"name": name, "currency": "TJS"})
    assert r.status_code == 201, r.text
    circle_id = r.json()["id"]
    if members:
        r = await owner.post(f"/circles/{circle_id}/invites", json={"expires_in_hours": 24})
        code = r.json()["code"]
        for member in members:
            r = await member.post("/circles/join", json={"code": code})
            assert r.status_code == 201, r.text
            r = await owner.post(f"/circles/{circle_id}/join-requests/{r.json()['id']}/approve")
            assert r.status_code == 200, r.text
    return circle_id
