"""Backend-driven UI: versions of the app's look and the bundle the app downloads.

The published bundle is kept in this process's memory and rebuilt only after a
publication (or once a minute, in case another process published), so the app's
request on every start costs no database query on the Raspberry Pi. The ETag lets
the app get «304 Not Modified» instead of the body when nothing changed.
"""

import hashlib
import json
import logging
import time
from typing import Any, get_args

import aiomysql
from pydantic import ValidationError

from app.core.db import db
from app.core.errors import Conflict, NotFound
from app.modules.ui import repository as repo
from app.modules.ui.schemas import (
    DEFAULT_COLORS,
    SCHEMA_VERSION,
    FontName,
    ThemeDoc,
    ThemeRadius,
    UiBody,
    UiBundle,
    UiMeta,
    UiVersionOut,
)

log = logging.getLogger("app.ui")

CACHE_SECONDS = 60
KEEP_ARCHIVED = 30


class _Cached:
    def __init__(self, body: bytes, etag: str) -> None:
        self.body = body
        self.etag = etag
        self.loaded_at = time.monotonic()


_cache: _Cached | None = None


def forget_cache() -> None:
    global _cache
    _cache = None


def _parse_body(raw: Any) -> UiBody:
    try:
        return UiBody.model_validate(raw)
    except ValidationError:
        # Saved by an older/newer server with another schema: fall back to the app's own look.
        log.exception("Stored UI version does not match the schema, serving defaults")
        return UiBody()


async def bundle() -> tuple[bytes, str]:
    """The published bundle as JSON bytes and its ETag."""
    global _cache
    cached = _cache
    if cached is not None and time.monotonic() - cached.loaded_at < CACHE_SECONDS:
        return cached.body, cached.etag
    async with db.connection() as conn:
        row = await repo.published(conn)
    if row is None:
        result = UiBundle(revision=0, schema_version=SCHEMA_VERSION, theme=ThemeDoc())
    else:
        body = _parse_body(row["body"])
        result = UiBundle(revision=row["revision"], schema_version=row["schema_version"], theme=body.theme)
    data = json.dumps(result.model_dump(mode="json", by_alias=True), ensure_ascii=False, separators=(",", ":"))
    raw = data.encode()
    etag = '"' + hashlib.sha256(raw).hexdigest()[:32] + '"'
    _cache = _Cached(raw, etag)
    return raw, etag


# --- admin (called by platform_admin inside its transaction, which writes the audit) ----


def meta() -> UiMeta:
    return UiMeta(
        schema_version=SCHEMA_VERSION,
        fonts=list(get_args(FontName)),
        color_tokens=list(DEFAULT_COLORS["light"]),
        defaults=DEFAULT_COLORS,
        radius_defaults=ThemeRadius(),
        json_schema=UiBody.model_json_schema(),
    )


def _out(row: dict[str, Any]) -> UiVersionOut:
    return UiVersionOut(**{**row, "body": _parse_body(row["body"])})


async def list_versions(conn: aiomysql.Connection, limit: int = 50) -> list[UiVersionOut]:
    return [_out(r) for r in await repo.list_versions(conn, limit)]


async def get_version(conn: aiomysql.Connection, version_id: int) -> UiVersionOut:
    row = await repo.get(conn, version_id)
    if row is None:
        raise NotFound("Версия не найдена", "ui_version_not_found")
    return _out(row)


async def create_draft(conn: aiomysql.Connection, body: UiBody, note: str | None, user_id: int) -> int:
    return await repo.create(
        conn, body=body.model_dump(mode="json"), schema_version=SCHEMA_VERSION, note=note, user_id=user_id
    )


async def update_draft(conn: aiomysql.Connection, version_id: int, body: UiBody, note: str | None) -> None:
    row = await repo.get(conn, version_id, for_update=True)
    if row is None:
        raise NotFound("Версия не найдена", "ui_version_not_found")
    if row["status"] != "draft":
        raise Conflict("Опубликованную версию менять нельзя, создайте черновик", "ui_version_not_draft")
    await repo.update_draft(
        conn, version_id, body=body.model_dump(mode="json"), schema_version=SCHEMA_VERSION, note=note
    )


async def delete_draft(conn: aiomysql.Connection, version_id: int) -> None:
    if await repo.delete_draft(conn, version_id) == 0:
        row = await repo.get(conn, version_id)
        if row is None:
            raise NotFound("Версия не найдена", "ui_version_not_found")
        raise Conflict("Удалить можно только черновик", "ui_version_not_draft")


async def publish(conn: aiomysql.Connection, version_id: int, user_id: int) -> tuple[int, int, bool]:
    """Publish a draft, or re-publish an old version as a copy (rollback).

    Returns (published version id, its revision, whether it was a rollback).
    Call ``forget_cache()`` after the transaction commits.
    """
    revision = await repo.lock_published(conn)
    row = await repo.get(conn, version_id, for_update=True)
    if row is None:
        raise NotFound("Версия не найдена", "ui_version_not_found")
    if row["status"] == "published":
        raise Conflict("Эта версия уже опубликована", "ui_version_already_published")
    body = _parse_body(row["body"])
    rollback = row["status"] == "archived"
    if rollback:
        note = f"Откат к версии {row['revision']}"
        version_id = await repo.create(
            conn, body=body.model_dump(mode="json"), schema_version=row["schema_version"], note=note, user_id=user_id
        )
    await repo.archive_published(conn)
    await repo.publish(conn, version_id, revision=revision, user_id=user_id)
    await repo.trim_archived(conn, KEEP_ARCHIVED)
    return version_id, revision, rollback
