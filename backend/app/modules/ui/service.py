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
from datetime import timedelta
from typing import Any, get_args

import aiomysql
from pydantic import ValidationError

from app.core.db import db
from app.core.errors import BadRequest, Conflict, NotFound
from app.core.security import utcnow
from app.modules.realtime.hub import hub
from app.modules.ui import repository as repo
from app.modules.ui.schemas import (
    BLOCK_TYPES,
    CONTENT_SINCE,
    DEFAULT_COLORS,
    DEFAULT_NAV,
    DEFAULT_PERSONAL_HOME,
    NAV_SINCE,
    SCHEMA_VERSION,
    SCREENS_SINCE,
    FontName,
    GradientToken,
    IconName,
    OpenUrlAction,
    QuickDefault,
    Route,
    Screen,
    SheetName,
    TextKey,
    ThemeDoc,
    ThemeRadius,
    Tone,
    UiBody,
    UiBundle,
    UiEvent,
    UiImageOut,
    UiMeta,
    UiStatOut,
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


# One cached bundle per kind of app: an older app gets only what it understands.
_cache: dict[int, _Cached] = {}
# Bumped on every publication. A request that read the database before the publication
# and finishes after it must not put the old bundle back into the cache.
_generation = 0


def forget_cache() -> None:
    global _generation
    _generation += 1
    _cache.clear()


async def announce_published(revision: int) -> int:
    """Tell every open app at once; phones in the background check when they come back.
    Returns how many open apps were told."""
    forget_cache()
    return await hub.broadcast({"type": "ui", "revision": revision})


async def announce_draft() -> int:
    """Admins' phones: the ones previewing drafts show the change right away, the others offer to."""
    return await hub.broadcast({"type": "ui", "draft": True}, admins_only=True)


def _parse_body(raw: Any) -> UiBody:
    try:
        return UiBody.model_validate(raw)
    except ValidationError:
        # Saved by an older/newer server with another schema: fall back to the app's own look.
        log.exception("Stored UI version does not match the schema, serving defaults")
        return UiBody()


def _dump(body: UiBody) -> dict[str, Any]:
    return body.model_dump(mode="json", by_alias=True)


def _for_schema_2(screen: Screen) -> Screen:
    """An app of stage 2 can't open links and doesn't know who a banner is for: leave those out
    rather than show a banner meant for someone else or a button that does nothing."""

    def old_app_can(block: Any) -> bool:
        show = getattr(block, "show", None)
        return not isinstance(getattr(block, "action", None), OpenUrlAction) and not (show and show.uses_conditions)

    return Screen(
        blocks=[b for b in screen.blocks if old_app_can(b)],
        fab=[f for f in screen.fab if not isinstance(f.action, OpenUrlAction)],
    )


def _encode(row: dict[str, Any] | None, *, level: int) -> tuple[bytes, str]:
    if row is None:
        result = UiBundle(revision=0, schema_version=SCHEMA_VERSION, theme=ThemeDoc())
    else:
        body = _parse_body(row["body"])
        result = UiBundle(revision=row["revision"] or 0, schema_version=row["schema_version"], theme=body.theme)
        if level >= NAV_SINCE:
            result.screens = dict(body.screens)
            result.nav = body.nav
            result.link_domains = body.link_domains
        elif level >= SCREENS_SINCE:
            home = body.screens.get("personal_home")
            result.screens = {"personal_home": _for_schema_2(home)} if home else {}
        if level >= CONTENT_SINCE:
            result.texts = dict(body.texts) or None
            result.notice = body.notice
            result.app_update = body.app_update
            result.announcement = body.announcement
    data = result.model_dump(mode="json", by_alias=True, exclude_none=True)
    raw = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode()
    etag = '"' + hashlib.sha256(raw).hexdigest()[:32] + '"'
    return raw, etag


async def bundle(client_schema: int = 1) -> tuple[bytes, str]:
    """The published bundle for an app that understands ``client_schema``, as JSON bytes and its ETag."""
    level = max(1, min(client_schema, SCHEMA_VERSION))
    cached = _cache.get(level)
    if cached is not None and time.monotonic() - cached.loaded_at < CACHE_SECONDS:
        return cached.body, cached.etag
    generation = _generation
    async with db.connection() as conn:
        row = await repo.published(conn)
    raw, etag = _encode(row, level=level)
    if generation == _generation:
        _cache[level] = _Cached(raw, etag)
    return raw, etag


async def preview_bundle() -> dict[str, Any]:
    """For platform admins: the draft being worked on, as the app would get it.

    A draft older than the last publication is a leftover (the work went on in another one,
    or was published): then the published version is shown, else the phone would show an
    old look right after a publication."""
    async with db.connection() as conn:
        draft = await repo.newest_draft(conn)
        published = await repo.published(conn)
    row = draft
    if draft is None or (
        published is not None
        and published["published_at"] is not None
        and draft["updated_at"] < published["published_at"]
    ):
        row = published
    raw, _ = _encode(row, level=SCHEMA_VERSION)
    data = json.loads(raw)
    data["preview"] = True
    data["draft"] = row is not None and row is draft
    return data


# --- admin (called by platform_admin inside its transaction, which writes the audit) ----


def meta() -> UiMeta:
    return UiMeta(
        schema_version=SCHEMA_VERSION,
        fonts=list(get_args(FontName)),
        color_tokens=list(DEFAULT_COLORS["light"]),
        gradient_tokens=list(get_args(GradientToken)),
        defaults=DEFAULT_COLORS,
        radius_defaults=ThemeRadius(),
        block_types=BLOCK_TYPES,
        routes=list(get_args(Route)),
        sheets=list(get_args(SheetName)),
        tones=list(get_args(Tone)),
        icons=list(get_args(IconName)),
        screen_defaults={"personal_home": DEFAULT_PERSONAL_HOME},
        nav_defaults=DEFAULT_NAV,
        text_keys=list(get_args(TextKey)),
        personal_categories=_personal_categories(),
        json_schema=UiBody.model_json_schema(),
    )


def _personal_categories() -> list[str]:
    from app.modules.circles.service import PERSONAL_CATEGORIES  # local: circles imports this module

    return [name for name, _, _ in PERSONAL_CATEGORIES]


async def quick_defaults(conn: aiomysql.Connection) -> list[QuickDefault]:
    """Quick buttons a new «Моё» starts with, from the published version (none if nothing is published)."""
    row = await repo.published(conn)
    return [] if row is None else _parse_body(row["body"]).quick_defaults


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
    return await repo.create(conn, body=_dump(body), schema_version=SCHEMA_VERSION, note=note, user_id=user_id)


async def update_draft(conn: aiomysql.Connection, version_id: int, body: UiBody, note: str | None) -> None:
    row = await repo.get(conn, version_id, for_update=True)
    if row is None:
        raise NotFound("Версия не найдена", "ui_version_not_found")
    if row["status"] != "draft":
        raise Conflict("Опубликованную версию менять нельзя, создайте черновик", "ui_version_not_draft")
    await repo.update_draft(conn, version_id, body=_dump(body), schema_version=SCHEMA_VERSION, note=note)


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
            conn, body=_dump(body), schema_version=row["schema_version"], note=note, user_id=user_id
        )
    await repo.archive_published(conn)
    await repo.publish(conn, version_id, revision=revision, user_id=user_id)
    await repo.trim_archived(conn, KEEP_ARCHIVED)
    return version_id, revision, rollback


# --- pictures and banner stats ---------------------------------------------------

MAX_IMAGE_BYTES = 1024 * 1024
_IMAGE_TYPES = {"png": "image/png", "jpg": "image/jpeg", "webp": "image/webp"}


def _image_ext(head: bytes) -> str | None:
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"
    if head.startswith(b"\xff\xd8\xff"):
        return "jpg"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "webp"
    return None


async def save_image(data: bytes, user_id: int) -> UiImageOut:
    if len(data) > MAX_IMAGE_BYTES:
        raise BadRequest("Картинка больше 1 МБ: уменьшите её", code="ui_image_too_large")
    ext = _image_ext(data[:16])
    if ext is None:
        raise BadRequest("Нужна картинка PNG, JPEG или WEBP", code="ui_image_bad_type")
    key = f"{hashlib.sha256(data).hexdigest()}.{ext}"
    async with db.transaction() as conn:
        await repo.save_image(conn, key=key, content_type=_IMAGE_TYPES[ext], data=data, user_id=user_id)
    return UiImageOut(key=key, url=f"/api/v1/ui/images/{key}")


async def image(key: str) -> tuple[bytes, str]:
    async with db.connection() as conn:
        row = await repo.get_image(conn, key)
    if row is None:
        raise NotFound("Картинка не найдена", "ui_image_not_found")
    return bytes(row["data"]), row["content_type"]


async def record_events(events: list[UiEvent]) -> None:
    counts: dict[tuple[str, str], list[int]] = {}
    for e in events:
        c = counts.setdefault((e.screen, e.block_id), [0, 0])
        c[0 if e.kind == "view" else 1] += 1
    async with db.transaction() as conn:
        await repo.add_stats(conn, utcnow().date(), [(s, b, v, t) for (s, b), (v, t) in sorted(counts.items())])


async def stats(days: int) -> list[UiStatOut]:
    since = utcnow().date() - timedelta(days=days - 1)
    async with db.connection() as conn:
        rows = await repo.stats_since(conn, since)
    return [
        UiStatOut(screen=r["screen"], block_id=r["block_id"], views=int(r["views"]), taps=int(r["taps"])) for r in rows
    ]
