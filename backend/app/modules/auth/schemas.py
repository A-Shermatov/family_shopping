from typing import Literal

from pydantic import EmailStr, Field

from app.core.grammar import Gender
from app.core.schemas import ApiModel


class RequestCodeIn(ApiModel):
    phone: str = Field(min_length=5, max_length=32)
    purpose: Literal["register", "reset_password"]


class RequestCodeOut(ApiModel):
    phone: str
    expires_in: int
    resend_in: int


class RegisterIn(ApiModel):
    phone: str = Field(min_length=5, max_length=32)
    code: str | None = Field(
        default=None, pattern=r"^\d{6}$", description="SMS-код; не нужен, если PHONE_VERIFICATION=false"
    )
    name: str = Field(min_length=1, max_length=100)
    password: str = Field(min_length=8, max_length=128)
    email: EmailStr | None = None
    gender: Gender | None = Field(default=None, description="Необязательно: для «добавил» / «добавила»")
    device_info: str | None = Field(default=None, max_length=255)


class LoginIn(ApiModel):
    phone: str = Field(min_length=5, max_length=32)
    password: str = Field(min_length=1, max_length=128)
    device_info: str | None = Field(default=None, max_length=255)


class RefreshIn(ApiModel):
    refresh_token: str = Field(min_length=20, max_length=200)


class ResetPasswordIn(ApiModel):
    phone: str = Field(min_length=5, max_length=32)
    code: str = Field(pattern=r"^\d{6}$")
    new_password: str = Field(min_length=8, max_length=128)


class ChangePasswordIn(ApiModel):
    old_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


class DeleteAccountIn(ApiModel):
    password: str = Field(min_length=1, max_length=128)


class TokenPair(ApiModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user_id: int


class AuthConfigOut(ApiModel):
    phone_verification: bool
    sms_available: bool
