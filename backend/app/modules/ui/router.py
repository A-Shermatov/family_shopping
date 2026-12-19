from typing import Annotated

from fastapi import APIRouter, Header, Response

from app.modules.ui import service

router = APIRouter(prefix="/ui", tags=["ui"])


def _matches(if_none_match: str | None, etag: str) -> bool:
    if not if_none_match:
        return False
    # nginx's gzip turns a strong ETag into a weak one (W/"..."): compare the value only.
    return any(tag.strip().removeprefix("W/") == etag for tag in if_none_match.split(","))


@router.get("/bundle")
async def get_bundle(if_none_match: Annotated[str | None, Header()] = None) -> Response:
    """The app's look as published in the admin panel. Open without sign-in, so the
    theme applies on the login screen too; it holds nothing private."""
    raw, etag = await service.bundle()
    headers = {"ETag": etag, "Cache-Control": "no-cache"}
    if _matches(if_none_match, etag):
        return Response(status_code=304, headers=headers)
    return Response(content=raw, media_type="application/json", headers=headers)
