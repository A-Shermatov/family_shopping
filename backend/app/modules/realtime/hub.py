"""Fan-out of «this circle changed» to phones listening to the SSE stream (GET /events).

One loop per API process reads new rows of ``circle_changes`` (filled by DB
triggers) — a single indexed query no matter how many phones are connected —
and puts a tiny message in each subscribed stream's queue. The phone then reloads only
what it shows. A write through this API wakes the loop at once (``poke``), so
phones see it instantly; changes from elsewhere (the worker, another API
process) are picked up within a second. The loop sleeps while nobody is connected.
"""

import asyncio
import contextlib
import logging
from collections import defaultdict
from datetime import timedelta

from app.core.db import db
from app.core.security import utcnow
from app.modules.circles import service as circles_service
from app.modules.realtime import repository as repo

log = logging.getLogger("app.realtime")

POLL_SECONDS = 1.0
BATCH = 1000
KEEP_CHANGES = timedelta(minutes=10)


QUEUE_SIZE = 100


class Connection:
    """One open event stream. Messages wait in a small queue that the stream drains."""

    def __init__(self, user_id: int, circle_ids: set[int], *, is_admin: bool = False) -> None:
        self.user_id = user_id
        self.circle_ids = circle_ids
        self.is_admin = is_admin  # platform admin: also hears about design drafts
        self.queue: asyncio.Queue[dict | None] = asyncio.Queue(maxsize=QUEUE_SIZE)
        self.closed = False

    async def send(self, message: dict) -> None:
        if self.closed:
            return
        try:
            self.queue.put_nowait(message)
        except asyncio.QueueFull:
            # A phone that doesn't read (stuck network): drop it; it reconnects and catches up.
            self.close()

    def close(self) -> None:
        """Ends the stream; the client reconnects."""
        if self.closed:
            return
        self.closed = True
        while not self.queue.empty():
            self.queue.get_nowait()
        self.queue.put_nowait(None)


class Hub:
    def __init__(self) -> None:
        self._connections: set[Connection] = set()
        self._by_circle: dict[int, set[Connection]] = defaultdict(set)
        self._by_user: dict[int, set[Connection]] = defaultdict(set)
        self._task: asyncio.Task[None] | None = None
        self._wake = asyncio.Event()
        self._poke = asyncio.Event()
        self._last_id: int | None = None

    @property
    def size(self) -> int:
        return len(self._connections)

    def add(self, conn: Connection) -> None:
        self._connections.add(conn)
        self._by_user[conn.user_id].add(conn)
        for cid in conn.circle_ids:
            self._by_circle[cid].add(conn)
        self._wake.set()

    def remove(self, conn: Connection) -> None:
        self._connections.discard(conn)
        self._by_user[conn.user_id].discard(conn)
        if not self._by_user[conn.user_id]:
            del self._by_user[conn.user_id]
        for cid in conn.circle_ids:
            self._by_circle[cid].discard(conn)
            if not self._by_circle[cid]:
                del self._by_circle[cid]

    def resubscribe(self, conn: Connection, circle_ids: set[int]) -> None:
        for cid in conn.circle_ids - circle_ids:
            self._by_circle[cid].discard(conn)
            if not self._by_circle[cid]:
                del self._by_circle[cid]
        for cid in circle_ids - conn.circle_ids:
            self._by_circle[cid].add(conn)
        conn.circle_ids = circle_ids

    # --- background loop --------------------------------------------------------

    def start(self) -> None:
        if self._task is None:
            self._task = asyncio.create_task(self._run(), name="realtime-hub")

    async def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._task
            self._task = None

    async def _run(self) -> None:
        while True:
            if not self._connections:
                # Nobody listening: sleep, and start from «now» when someone connects.
                self._last_id = None
                self._wake.clear()
                await self._wake.wait()
            self._poke.clear()
            try:
                await self.poll_once()
            except Exception:
                log.exception("Realtime poll failed")
            with contextlib.suppress(TimeoutError):
                await asyncio.wait_for(self._poke.wait(), POLL_SECONDS)

    def poke(self) -> None:
        """Something was just written: look for changes now instead of in up to a second."""
        if self._connections:
            self._poke.set()

    async def poll_once(self) -> None:
        async with db.connection() as conn:
            if self._last_id is None:
                self._last_id = await repo.last_change_id(conn)
                return
            rows = await repo.changes_after(conn, self._last_id, BATCH)
        if not rows:
            return
        self._last_id = rows[-1]["id"]
        circles = {r["circle_id"] for r in rows}
        users = {r["user_id"] for r in rows if r["user_id"] is not None}
        await self.dispatch(circles, users)

    async def dispatch(self, circles: set[int], users: set[int]) -> None:
        # Someone joined / left / was blocked: their circle list changed — follow it.
        for uid in users:
            conns = self._by_user.get(uid)
            if conns:
                ids = await my_circle_ids(uid)
                for c in list(conns):
                    self.resubscribe(c, ids)
        sends = []
        for c in list(self._connections):
            changed = sorted(circles & c.circle_ids)
            reload_circles = c.user_id in users
            if changed or reload_circles:
                sends.append(self._safe_send(c, {"type": "changed", "circle_ids": changed, "circles": reload_circles}))
        if sends:
            log.info("Live updates: circles %s changed, told %s connection(s)", sorted(circles), len(sends))
        await asyncio.gather(*sends)

    async def broadcast(self, message: dict, *, admins_only: bool = False) -> int:
        """Send one message to every connected phone (or only platform admins'), e.g. «the design changed».

        Only this process's sockets: the API runs as one uvicorn process. With several, this
        would need a table like ``circle_changes`` that every process reads."""
        conns = [c for c in self._connections if c.is_admin or not admins_only]
        await asyncio.gather(*(self._safe_send(c, message) for c in conns))
        if conns:
            log.info("Live updates: %s sent to %s connection(s)", message.get("type"), len(conns))
        return len(conns)

    async def _safe_send(self, conn: Connection, message: dict) -> None:
        try:
            await conn.send(message)
        except Exception:
            conn.close()


async def my_circle_ids(user_id: int) -> set[int]:
    return {c.id for c in await circles_service.list_my_circles(user_id)}


hub = Hub()


async def cleanup_old_changes() -> None:
    """Called by the worker: the log only needs the last few minutes."""
    async with db.transaction() as conn:
        await repo.delete_older_than(conn, utcnow() - KEEP_CHANGES)
