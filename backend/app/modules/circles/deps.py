"""FastAPI dependencies that check circle-level permissions on every request."""

from dataclasses import dataclass
from datetime import datetime
from typing import Annotated

from fastapi import Depends

from app.core.db import db
from app.core.errors import Forbidden, NotFound
from app.core.security import utcnow
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.circles import repository as repo


@dataclass(frozen=True, slots=True)
class Membership:
    user: CurrentUser
    circle_id: int
    circle_name: str
    currency: str
    role: str
    can_view_reports_flag: bool
    kind: str = "family"

    @property
    def user_id(self) -> int:
        return self.user.id

    @property
    def is_owner(self) -> bool:
        return self.role == "owner"

    @property
    def is_manager(self) -> bool:
        """Owner or admin: may approve join requests."""
        return self.role in ("owner", "admin")

    @property
    def is_personal(self) -> bool:
        """«Моё»: a one-person circle for one's own expenses."""
        return self.kind == "personal"

    @property
    def can_view_reports(self) -> bool:
        return self.is_owner or self.can_view_reports_flag


async def circle_member(circle_id: int, user: Annotated[CurrentUser, Depends(get_current_user)]) -> Membership:
    async with db.connection() as conn:
        row = await repo.get_membership(conn, circle_id, user.id)
    # Not a member and "no such circle" look the same, so ids can't be probed.
    if row is None or row["is_archived"]:
        raise NotFound("Круг не найден", code="circle_not_found")
    blocked_until: datetime | None = row["blocked_until"]
    if blocked_until is not None and blocked_until > utcnow():
        raise Forbidden(
            "Владелец круга временно ограничил ваш доступ",
            code="member_blocked",
            details={"until": blocked_until.isoformat() + "Z", "reason": row["blocked_reason"]},
        )
    return Membership(
        user=user,
        circle_id=circle_id,
        circle_name=row["circle_name"],
        currency=row["currency"],
        role=row["role"],
        can_view_reports_flag=bool(row["can_view_reports"]),
        kind=row["kind"],
    )


async def circle_manager(m: Annotated[Membership, Depends(circle_member)]) -> Membership:
    if not m.is_manager:
        raise Forbidden("Только владелец или администратор круга", code="circle_manager_required")
    return m


async def circle_owner(m: Annotated[Membership, Depends(circle_member)]) -> Membership:
    if not m.is_owner:
        raise Forbidden("Только владелец круга", code="circle_owner_required")
    return m


async def circle_reports(m: Annotated[Membership, Depends(circle_member)]) -> Membership:
    if not m.can_view_reports:
        raise Forbidden("Нет доступа к отчётам круга", code="reports_forbidden")
    return m


Member = Annotated[Membership, Depends(circle_member)]
Manager = Annotated[Membership, Depends(circle_manager)]
Owner = Annotated[Membership, Depends(circle_owner)]
ReportsViewer = Annotated[Membership, Depends(circle_reports)]
