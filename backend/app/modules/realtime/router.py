import asyncio
import json
import logging
from collections.abc import AsyncIterator
from datetime import UTC, datetime
from typing import Annotated

from fastapi import APIRouter, Depends
from fastapi.responses import StreamingResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.errors import Unauthorized
from app.core.security import decode_access_token
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.realtime.hub import Connection, hub, my_circle_ids

router = APIRouter(tags=["realtime"])
log = logging.getLogger("app.realtime")

KEEPALIVE_SECONDS = 25  # a comment line so proxies (nginx, ngrok) and the phone see the stream is alive
RETRY_MS = 3000
_bearer = HTTPBearer(auto_error=False)


def _event(message: dict) -> str:
    return f"data: {json.dumps(message, ensure_ascii=False, separators=(',', ':'))}\n\n"


@router.get(
    "/events",
    response_class=StreamingResponse,
    responses={200: {"content": {"text/event-stream": {}}}},
)
async def events(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
) -> StreamingResponse:
    """Live updates as Server-Sent Events (plain HTTP, one-way: server → phone).

    Send the usual ``Authorization: Bearer <access token>``. Each event is one ``data:`` line of JSON:

    * ``{"type": "ready"}`` — right after connecting;
    * ``{"type": "changed", "circle_ids": [5], "circles": false}`` — reload those circles
      (``circles: true`` — your list of circles changed);
    * ``{"type": "ui", "revision": 7}`` — a new design was published: fetch GET /ui/bundle again;
      platform admins also get ``{"type": "ui", "draft": true}`` when a design draft is saved.

    Lines starting with ``:`` every 25 s are keep-alives. The stream ends when the access token
    expires: refresh it and connect again (a 401 here means the same).
    """
    if creds is None:  # get_current_user already refused, this is for type checkers
        raise Unauthorized("Требуется вход", code="not_authenticated")
    expires = datetime.fromtimestamp(decode_access_token(creds.credentials)["exp"], UTC)
    conn = Connection(user.id, await my_circle_ids(user.id), is_admin=user.is_platform_admin)

    async def stream() -> AsyncIterator[str]:
        hub.add(conn)
        log.info("Live updates: user %s connected, circles %s (%s online)", user.id, sorted(conn.circle_ids), hub.size)
        try:
            yield f"retry: {RETRY_MS}\n" + _event({"type": "ready"})
            while not conn.closed:
                left = (expires - datetime.now(UTC)).total_seconds()
                if left <= 0:
                    break  # the token ran out: the phone refreshes it and reconnects
                try:
                    message = await asyncio.wait_for(conn.queue.get(), timeout=min(KEEPALIVE_SECONDS, left))
                except TimeoutError:
                    yield ": ping\n\n"
                    continue
                if message is None:
                    break
                yield _event(message)
        finally:
            # Runs on every end, including the phone hanging up (Starlette cancels the generator).
            hub.remove(conn)
            log.info("Live updates: user %s disconnected (%s online)", user.id, hub.size)

    return StreamingResponse(
        stream(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )
