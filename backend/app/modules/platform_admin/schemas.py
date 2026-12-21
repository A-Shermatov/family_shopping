from datetime import date
from typing import Any, Generic, Literal, TypeVar

from pydantic import Field

from app.core.schemas import ApiModel, Money, UtcDateTime


class CurrencyTotal(ApiModel):
    currency: str
    total: Money
    count: int
    circles: int


class DayCount(ApiModel):
    day: date
    count: int


class PlatformStats(ApiModel):
    period_days: int
    users_total: int
    users_new: int
    users_blocked: int
    circles_active: int
    circles_new: int
    items_created: int
    items_purchased: int
    expenses_count: int
    dau: int
    mau: int
    expenses_by_currency: list[CurrencyTotal]
    registrations: list[DayCount]


class AdminUserOut(ApiModel):
    id: int
    phone: str
    email: str | None
    name: str
    gender: Literal["male", "female"] | None = None
    avatar_url: str | None
    is_platform_admin: bool
    is_blocked: bool
    blocked_reason: str | None
    last_seen_at: UtcDateTime | None
    created_at: UtcDateTime
    circles_count: int


class AdminMembership(ApiModel):
    circle_id: int
    name: str
    is_archived: bool
    role: str
    can_view_reports: bool
    blocked_until: UtcDateTime | None


class AdminUserDetail(AdminUserOut):
    circles: list[AdminMembership]


class AdminCircleOut(ApiModel):
    id: int
    name: str
    currency: str
    owner_id: int
    is_archived: bool
    members_count: int
    created_at: UtcDateTime


T = TypeVar("T")


class ListResponse(ApiModel, Generic[T]):
    items: list[T]
    total: int


class BlockUserIn(ApiModel):
    reason: str | None = Field(default=None, max_length=255)


class SetAdminIn(ApiModel):
    is_platform_admin: bool


class TransferOwnerIn(ApiModel):
    user_id: int


class GlobalCategoryIn(ApiModel):
    name: str = Field(min_length=1, max_length=60)
    item_type: Literal["product", "service", "both"] = "both"
    color: str | None = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")
    icon: str | None = Field(default=None, max_length=32)
    sort_order: int = 500


class GlobalCategoryUpdate(ApiModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    item_type: Literal["product", "service", "both"] | None = None
    color: str | None = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")
    icon: str | None = Field(default=None, max_length=32)
    sort_order: int | None = None
    is_archived: bool | None = None


class SettingsUpdate(ApiModel):
    max_circle_members: int | None = Field(default=None, ge=2, le=500)
    max_circles_per_user: int | None = Field(default=None, ge=1, le=100)
    receipts_enabled: bool | None = None
    export_enabled: bool | None = None


class BroadcastIn(ApiModel):
    title: str = Field(min_length=1, max_length=200)
    body: str = Field(min_length=1, max_length=500)
    segment: Literal["all", "admins"] = "all"


class BroadcastOut(ApiModel):
    queued: int


class AuditOut(ApiModel):
    id: int
    admin_user_id: int
    action: str
    target_type: str
    target_id: int | None
    payload: dict[str, Any] | None
    ip_address: str | None
    created_at: UtcDateTime


class TemporaryPasswordOut(ApiModel):
    password: str
