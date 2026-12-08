from typing import Annotated, Literal

from fastapi import APIRouter, Depends
from pydantic import Field

from app.core.schemas import ApiModel, OkResponse
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.notifications import service

router = APIRouter(prefix="/me/devices", tags=["notifications"])
Me = Annotated[CurrentUser, Depends(get_current_user)]


class DeviceIn(ApiModel):
    token: str = Field(min_length=20, max_length=512, pattern=r"^[\x21-\x7e]+$")
    platform: Literal["android", "ios", "web"]


class DeviceDeleteIn(ApiModel):
    token: str = Field(min_length=20, max_length=512)


@router.post("", response_model=OkResponse)
async def register_device(body: DeviceIn, user: Me) -> OkResponse:
    """Register the FCM token of this app install. Call after login and whenever FCM rotates the token."""
    await service.register_device(user.id, body.token, body.platform)
    return OkResponse()


@router.post("/unregister", response_model=OkResponse)
async def unregister_device(body: DeviceDeleteIn, user: Me) -> OkResponse:
    """Call on logout so the phone stops receiving this account's pushes."""
    await service.unregister_device(user.id, body.token)
    return OkResponse()
