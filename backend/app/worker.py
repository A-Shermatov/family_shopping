"""Background worker: ``python -m app.worker``.

* Reads due rows from ``notification_outbox`` (SELECT ... FOR UPDATE SKIP LOCKED,
  so several workers can run at once) and delivers them through FCM.
* Once a minute adds repeating items whose day has come and trims the realtime change log.
"""

import asyncio
import contextlib
import logging
import signal
import time

from app.core.config import get_settings
from app.core.db import db
from app.modules.items import service as items
from app.modules.notifications import service as notifications
from app.modules.notifications.push import make_sender
from app.modules.realtime.hub import cleanup_old_changes

log = logging.getLogger("app.worker")
RECURRING_EVERY_SECONDS = 60


async def run() -> None:
    settings = get_settings()
    logging.basicConfig(level=settings.log_level, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    await db.connect(settings)
    sender = make_sender()
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop.set)

    log.info("Worker started (push provider=%s)", settings.push_provider)
    next_recurring = 0.0
    try:
        while not stop.is_set():
            if time.monotonic() >= next_recurring:
                next_recurring = time.monotonic() + RECURRING_EVERY_SECONDS
                try:
                    added = await items.run_due_recurring()
                    if added:
                        log.info("Repeating items processed: %s", added)
                    await cleanup_old_changes()
                except Exception:
                    log.exception("Minute jobs failed")
            try:
                processed = await notifications.deliver_batch(sender)
            except Exception:
                log.exception("Delivery batch failed")
                processed = 0
            if processed == 0:
                with contextlib.suppress(TimeoutError):
                    await asyncio.wait_for(stop.wait(), timeout=settings.worker_poll_seconds)
    finally:
        await sender.close()
        await db.disconnect()
        log.info("Notification worker stopped")


if __name__ == "__main__":
    asyncio.run(run())
