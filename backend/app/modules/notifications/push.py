"""Push delivery providers: Firebase Cloud Messaging (HTTP v1) or a log-only sender for development."""

import asyncio
import logging
from dataclasses import dataclass
from typing import Literal, Protocol

import httpx

from app.core.config import get_settings

log = logging.getLogger("app.push")

Outcome = Literal["ok", "invalid_token", "retry"]


@dataclass(slots=True)
class PushResult:
    outcome: Outcome
    error: str | None = None


class PushSender(Protocol):
    async def send(
        self, token: str, title: str, body: str, data: dict[str, str], tag: str | None = None
    ) -> PushResult: ...

    async def send_data(self, token: str, data: dict[str, str]) -> PushResult:
        """A silent push: nothing is shown, the app handles ``data`` (even in the background)."""
        ...

    async def close(self) -> None: ...


class LogPushSender:
    async def send(self, token: str, title: str, body: str, data: dict[str, str], tag: str | None = None) -> PushResult:
        log.info("PUSH -> %s…: %s | %s | %s%s", token[:12], title, body, data, f" (tag {tag})" if tag else "")
        return PushResult("ok")

    async def send_data(self, token: str, data: dict[str, str]) -> PushResult:
        log.info("PUSH (silent) -> %s…: %s", token[:12], data)
        return PushResult("ok")

    async def close(self) -> None:
        return None


class FcmPushSender:
    SCOPE = "https://www.googleapis.com/auth/firebase.messaging"

    def __init__(self, project_id: str, credentials_file: str) -> None:
        from google.oauth2 import service_account

        self._credentials = service_account.Credentials.from_service_account_file(credentials_file, scopes=[self.SCOPE])
        self._url = f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"
        self._client = httpx.AsyncClient(timeout=10)
        self._lock = asyncio.Lock()

    async def _access_token(self) -> str:
        async with self._lock:
            if not self._credentials.valid:
                from google.auth.transport.requests import Request

                await asyncio.to_thread(self._credentials.refresh, Request())
            return self._credentials.token

    async def send(self, token: str, title: str, body: str, data: dict[str, str], tag: str | None = None) -> PushResult:
        android_notification: dict[str, str] = {"channel_id": "default"}
        if tag:
            # A newer push with the same tag replaces the older one in the notification shade.
            android_notification["tag"] = tag
        message = {
            "message": {
                "token": token,
                "notification": {"title": title, "body": body},
                "data": data,
                "android": {"priority": "high", "notification": android_notification},
                "apns": {
                    "payload": {"aps": {"sound": "default"}},
                    **({"headers": {"apns-collapse-id": tag[:64]}} if tag else {}),
                },
            }
        }
        return await self._post(message)

    async def send_data(self, token: str, data: dict[str, str]) -> PushResult:
        message = {
            "message": {
                "token": token,
                "data": data,
                "android": {"priority": "high"},
                "apns": {
                    "headers": {"apns-push-type": "background", "apns-priority": "5"},
                    "payload": {"aps": {"content-available": 1}},
                },
            }
        }
        return await self._post(message)

    async def _post(self, message: dict) -> PushResult:
        try:
            response = await self._client.post(
                self._url, json=message, headers={"Authorization": f"Bearer {await self._access_token()}"}
            )
        except httpx.HTTPError as exc:
            return PushResult("retry", f"network: {exc}")
        if response.status_code == 200:
            return PushResult("ok")
        text = response.text[:300]
        if (
            response.status_code == 404
            or "UNREGISTERED" in text
            or (response.status_code == 400 and "registration token" in text.lower())
        ):
            return PushResult("invalid_token", text)
        if response.status_code in (429, 500, 502, 503, 504):
            return PushResult("retry", f"{response.status_code}: {text}")
        return PushResult(
            "invalid_token" if response.status_code == 400 else "retry", f"{response.status_code}: {text}"
        )

    async def close(self) -> None:
        await self._client.aclose()


def make_sender() -> PushSender:
    settings = get_settings()
    if settings.push_provider == "fcm":
        if not settings.fcm_project_id or not settings.fcm_credentials_file:
            raise RuntimeError("PUSH_PROVIDER=fcm needs FCM_PROJECT_ID and FCM_CREDENTIALS_FILE")
        return FcmPushSender(settings.fcm_project_id, settings.fcm_credentials_file)
    return LogPushSender()
