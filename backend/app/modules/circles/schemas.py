from typing import Literal

from pydantic import Field

from app.core.schemas import ApiModel, Money, UtcDateTime
from app.modules.users.schemas import PersonRef

Role = Literal["owner", "admin", "member"]
Currency = Field(default="TJS", pattern=r"^[A-Z]{3}$")


class CircleCreateIn(ApiModel):
    name: str = Field(min_length=1, max_length=100)
    currency: str = Currency


class CircleUpdateIn(ApiModel):
    name: str | None = Field(default=None, min_length=1, max_length=100)
    currency: str | None = Field(default=None, pattern=r"^[A-Z]{3}$")
    monthly_budget: Money | None = Field(default=None, description="Бюджет на месяц; null — без бюджета")
    track_balances: bool | None = Field(default=None, description="Считать, кто кому должен")


class CircleOut(ApiModel):
    id: int
    name: str
    kind: Literal["family", "personal"] = Field(description="personal — «Моё»: только свои расходы")
    currency: str
    role: Role
    can_view_reports: bool
    can_manage_requests: bool
    members_count: int
    monthly_budget: Money | None
    track_balances: bool
    created_at: UtcDateTime
    new_count: int = Field(
        default=0, description="Позиции в «Нужно купить», которые добавили другие после вашего последнего просмотра"
    )


class MemberOut(ApiModel):
    user: PersonRef
    role: Role
    can_view_reports: bool
    is_blocked: bool
    blocked_until: UtcDateTime | None
    blocked_reason: str | None
    joined_at: UtcDateTime


class PermissionsIn(ApiModel):
    can_view_reports: bool


class RoleIn(ApiModel):
    role: Literal["admin", "member"]


class BlockIn(ApiModel):
    until: UtcDateTime = Field(description="Блокировка действует до этого момента (UTC, если без часового пояса)")
    reason: str | None = Field(default=None, max_length=255)


class TransferOwnershipIn(ApiModel):
    user_id: int


class InviteCreateIn(ApiModel):
    expires_in_hours: int = Field(default=72, ge=1, le=24 * 30)
    max_uses: int | None = Field(default=None, ge=1, le=100)


class InviteOut(ApiModel):
    id: int
    code: str
    link: str
    expires_at: UtcDateTime
    max_uses: int | None
    uses_count: int
    created_by: PersonRef


class JoinIn(ApiModel):
    code: str = Field(min_length=6, max_length=16)


class JoinRequestOut(ApiModel):
    id: int
    circle_id: int
    circle_name: str
    user: PersonRef
    status: Literal["pending", "approved", "rejected", "cancelled"]
    created_at: UtcDateTime
    decided_at: UtcDateTime | None


class PersonalIn(ApiModel):
    currency: str = Currency
    from_circle_id: int | None = Field(default=None, description="Сделать личным круг, где вы единственный участник")
