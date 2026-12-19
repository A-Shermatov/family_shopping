import asyncio
import contextlib
import logging

from fastapi import APIRouter, WebSocket, WebSocketDisconnect

from app.core.errors import AppError
from app.modules.auth.deps import authenticate
from app.modules.realtime.hub import Connection, hub, my_circle_ids

router = APIRouter(tags=["realtime"])
log = logging.getLogger("app.realtime")

AUTH_TIMEOUT = 10


@router.websocket("/ws")
async def updates(ws: WebSocket) -> None:
    """Live updates.

    1. Connect, send ``{"token": "<access token>"}`` as the first message
       (not in the URL, so it never lands in proxy logs).
    2. Receive ``{"type": "ready"}``, then ``{"type": "changed", "circle_ids": [5], "circles": false}``
       whenever something changes (``circles: true`` — your list of circles changed). Reload what you show.
       ``{"type": "ui", "revision": 7}`` — a new design was published: fetch GET /ui/bundle again.
       Platform admins also get ``{"type": "ui", "draft": true}`` when a design draft is saved.
    3. Closed with code 4401 when the token is invalid or expired: refresh it and reconnect.
    """
    await ws.accept()
    try:
        first = await asyncio.wait_for(ws.receive_json(), timeout=AUTH_TIMEOUT)
        user = await authenticate(str(first.get("token", "")))
    except (TimeoutError, AppError, ValueError, AttributeError, KeyError, WebSocketDisconnect) as exc:
        reason = exc.code if isinstance(exc, AppError) else type(exc).__name__
        log.info("Live updates: connection refused (%s)", reason)
        with contextlib.suppress(Exception):
            await ws.close(code=4401)
        return

    conn = Connection(ws, user.id, await my_circle_ids(user.id), is_admin=user.is_platform_admin)
    hub.add(conn)
    log.info("Live updates: user %s connected, circles %s (%s online)", user.id, sorted(conn.circle_ids), hub.size)
    try:
        await conn.send({"type": "ready"})
        while True:
            message = await ws.receive_json()
            if isinstance(message, dict) and message.get("type") == "ping":
                await conn.send({"type": "pong"})
            elif isinstance(message, dict) and message.get("type") == "circles":
                hub.resubscribe(conn, await my_circle_ids(user.id))  # e.g. after creating a circle
    except (WebSocketDisconnect, RuntimeError):
        pass
    finally:
        hub.remove(conn)
        log.info("Live updates: user %s disconnected (%s online)", user.id, hub.size)
