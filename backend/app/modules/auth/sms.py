"""SMS delivery for one-time codes.

Only a development "console" sender exists for now: it writes the code to the log.
A real provider (e.g. a local Tajik SMS gateway) is added by implementing
``SmsSender`` and selecting it with ``SMS_PROVIDER``.
"""

import logging
from typing import Protocol

from app.core.config import get_settings
from app.core.phone import mask_phone

log = logging.getLogger("app.sms")


class SmsSender(Protocol):
    async def send_code(self, phone: str, code: str) -> None: ...


class ConsoleSmsSender:
    def __init__(self) -> None:
        # Tests read the last code from here instead of a real phone.
        self.sent: dict[str, str] = {}

    async def send_code(self, phone: str, code: str) -> None:
        self.sent[phone] = code
        if get_settings().app_env == "prod":
            log.warning("SMS_PROVIDER=console in production: code for %s not delivered", mask_phone(phone))
        else:
            log.info("SMS code for %s: %s", phone, code)


class DisabledSmsSender:
    async def send_code(self, phone: str, code: str) -> None:
        log.error("SMS sending is disabled; code for %s was not sent", mask_phone(phone))


_console = ConsoleSmsSender()


def get_sms_sender() -> SmsSender:
    provider = get_settings().sms_provider
    if provider == "console":
        return _console
    return DisabledSmsSender()


def console_sender() -> ConsoleSmsSender:
    return _console
