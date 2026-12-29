from typing import Annotated

from fastapi import APIRouter, Depends, Request, status

from app.core.request import client_ip
from app.core.schemas import OkResponse
from app.modules.auth import service
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.auth.schemas import (
    AuthConfigOut,
    ChangePasswordIn,
    DeleteAccountIn,
    LoginIn,
    RefreshIn,
    RegisterIn,
    RequestCodeIn,
    RequestCodeOut,
    ResetPasswordIn,
    TokenPair,
)

router = APIRouter(prefix="/auth", tags=["auth"])


@router.get("/config", response_model=AuthConfigOut)
async def auth_config() -> AuthConfigOut:
    """What the sign-up screen should ask for: an SMS code or not."""
    return service.auth_config()


@router.post("/request-code", response_model=RequestCodeOut, status_code=status.HTTP_202_ACCEPTED)
async def request_code(body: RequestCodeIn, request: Request) -> RequestCodeOut:
    """Send a 6-digit SMS code for registration or password reset."""
    return await service.request_code(body.phone, body.purpose, client_ip(request))


@router.post("/register", response_model=TokenPair, status_code=status.HTTP_201_CREATED)
async def register(body: RegisterIn) -> TokenPair:
    return await service.register(
        phone_raw=body.phone,
        code=body.code,
        name=body.name,
        password=body.password,
        email=body.email,
        device_info=body.device_info,
        gender=body.gender,
    )


@router.post("/login", response_model=TokenPair)
async def login(body: LoginIn) -> TokenPair:
    return await service.login(phone_raw=body.phone, password=body.password, device_info=body.device_info)


@router.post("/refresh", response_model=TokenPair)
async def refresh(body: RefreshIn) -> TokenPair:
    return await service.refresh(body.refresh_token)


@router.post("/logout", response_model=OkResponse)
async def logout(body: RefreshIn) -> OkResponse:
    await service.logout(body.refresh_token)
    return OkResponse()


@router.post("/logout-all", response_model=OkResponse)
async def logout_all(user: Annotated[CurrentUser, Depends(get_current_user)]) -> OkResponse:
    await service.logout_everywhere(user.id)
    return OkResponse()


@router.post("/reset-password", response_model=OkResponse)
async def reset_password(body: ResetPasswordIn) -> OkResponse:
    await service.reset_password(phone_raw=body.phone, code=body.code, new_password=body.new_password)
    return OkResponse()


@router.post("/change-password", response_model=TokenPair)
async def change_password(body: ChangePasswordIn, user: Annotated[CurrentUser, Depends(get_current_user)]) -> TokenPair:
    """Changes the password, ends all other sessions and returns fresh tokens for this device."""
    return await service.change_password(user.id, body.old_password, body.new_password, None)


@router.post("/delete-account", response_model=OkResponse)
async def delete_account(body: DeleteAccountIn, user: Annotated[CurrentUser, Depends(get_current_user)]) -> OkResponse:
    """Deletes the account and personal data for good (Google Play requires it in the app)."""
    await service.delete_account(user.id, body.password)
    return OkResponse()
