from typing import Annotated

from fastapi import APIRouter, Depends

from app.core.schemas import OkResponse
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.users import service
from app.modules.users.schemas import (
    AliasIn,
    NotificationSettings,
    NotificationSettingsUpdate,
    UserOut,
    UserUpdateIn,
)

router = APIRouter(tags=["users"])
Me = Annotated[CurrentUser, Depends(get_current_user)]


@router.get("/me", response_model=UserOut)
async def get_me(user: Me) -> dict:
    return await service.get_me(user.id)


@router.patch("/me", response_model=UserOut)
async def update_me(body: UserUpdateIn, user: Me) -> dict:
    return await service.update_me(user.id, body.model_dump(exclude_unset=True))


@router.get("/me/notification-settings", response_model=NotificationSettings)
async def get_notification_settings(user: Me) -> dict:
    return await service.get_notification_settings(user.id)


@router.patch("/me/notification-settings", response_model=NotificationSettings)
async def update_notification_settings(body: NotificationSettingsUpdate, user: Me) -> dict:
    return await service.update_notification_settings(user.id, body.model_dump(exclude_none=True))


@router.put("/users/{user_id}/alias", response_model=OkResponse)
async def set_alias(user_id: int, body: AliasIn, user: Me) -> OkResponse:
    """Set how *you* see another member (e.g. «Папа»). Other people don't see it."""
    await service.set_alias(user.id, user_id, body.alias)
    return OkResponse()


@router.delete("/users/{user_id}/alias", response_model=OkResponse)
async def delete_alias(user_id: int, user: Me) -> OkResponse:
    await service.delete_alias(user.id, user_id)
    return OkResponse()
