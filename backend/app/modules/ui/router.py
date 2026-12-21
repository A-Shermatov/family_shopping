from typing import Annotated

from fastapi import APIRouter, Depends, Header, Path, Response

from app.core.schemas import OkResponse
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.ui import service
from app.modules.ui.schemas import UiEventsIn

router = APIRouter(prefix="/ui", tags=["ui"])


def _matches(if_none_match: str | None, etag: str) -> bool:
    if not if_none_match:
        return False
    # nginx's gzip turns a strong ETag into a weak one (W/"..."): compare the value only.
    return any(tag.strip().removeprefix("W/") == etag for tag in if_none_match.split(","))


@router.get("/bundle")
async def get_bundle(
    if_none_match: Annotated[str | None, Header()] = None,
    x_ui_schema: Annotated[str | None, Header()] = None,
) -> Response:
    """The app's look as published in the admin panel. Open without sign-in, so the
    theme applies on the login screen too; it holds nothing private.

    ``X-UI-Schema`` says what the app understands; an app without it gets the theme only."""
    try:
        client_schema = int(x_ui_schema or 1)
    except ValueError:
        client_schema = 1
    raw, etag = await service.bundle(client_schema)
    headers = {"ETag": etag, "Cache-Control": "no-cache"}
    if _matches(if_none_match, etag):
        return Response(status_code=304, headers=headers)
    return Response(content=raw, media_type="application/json", headers=headers)


@router.get("/images/{key}")
async def get_image(key: Annotated[str, Path(pattern=r"^[0-9a-f]{64}\.(png|jpg|webp)$")]) -> Response:
    """A picture of a banner or the announcement. Named by its content, so it never changes:
    phones and nginx may keep it for a year."""
    data, content_type = await service.image(key)
    return Response(
        content=data,
        media_type=content_type,
        headers={"Cache-Control": "public, max-age=31536000, immutable", "X-Content-Type-Options": "nosniff"},
    )


@router.post("/events", response_model=OkResponse)
async def post_events(body: UiEventsIn, user: Annotated[CurrentUser, Depends(get_current_user)]) -> OkResponse:
    """Views and taps of banners for the admin panel's statistics (counts only, no names)."""
    await service.record_events(body.events)
    return OkResponse()
