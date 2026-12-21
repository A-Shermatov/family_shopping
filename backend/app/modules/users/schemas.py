from typing import Literal

from pydantic import EmailStr, Field

from app.core.grammar import Gender
from app.core.schemas import ApiModel, UtcDateTime

Theme = Literal["system", "light", "dark"]


class UserOut(ApiModel):
    id: int
    phone: str
    email: str | None
    name: str
    # None — не указан: тексты о человеке пишутся нейтрально («добавил(а)»).
    gender: Gender | None = None
    avatar_url: str | None
    theme: Theme
    is_platform_admin: bool
    created_at: UtcDateTime


class UserUpdateIn(ApiModel):
    name: str | None = Field(default=None, min_length=1, max_length=100)
    # Send null to go back to «не указан».
    gender: Gender | None = None
    # Send "" or null to remove the email.
    email: EmailStr | Literal[""] | None = None
    avatar_url: str | None = Field(default=None, max_length=500)
    theme: Theme | None = None


class AliasIn(ApiModel):
    alias: str = Field(min_length=1, max_length=50)


class PersonRef(ApiModel):
    """How one user is shown to another: the viewer's alias wins over the profile name."""

    id: int
    display_name: str
    name: str
    alias: str | None = None
    avatar_url: str | None = None
    gender: Gender | None = None


class NotificationSettings(ApiModel):
    urgent_items: bool
    new_items: bool
    items_taken: bool
    items_bought: bool
    join_requests: bool
    weekly_report: bool
    quiet_hours: bool


class NotificationSettingsUpdate(ApiModel):
    urgent_items: bool | None = None
    new_items: bool | None = None
    items_taken: bool | None = None
    items_bought: bool | None = None
    join_requests: bool | None = None
    weekly_report: bool | None = None
    quiet_hours: bool | None = None
