from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Query, status

from app.core.schemas import OkResponse
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.circles import service
from app.modules.circles.deps import Manager, Member, Owner
from app.modules.circles.schemas import (
    BlockIn,
    CircleCreateIn,
    CircleOut,
    CircleUpdateIn,
    InviteCreateIn,
    InviteOut,
    JoinIn,
    JoinRequestOut,
    MemberOut,
    PermissionsIn,
    PersonalIn,
    RoleIn,
    TransferOwnershipIn,
)

router = APIRouter(prefix="/circles", tags=["circles"])
Me = Annotated[CurrentUser, Depends(get_current_user)]


# Static paths first so they don't collide with /{circle_id}.


@router.post("/join", response_model=JoinRequestOut, status_code=status.HTTP_201_CREATED)
async def join(body: JoinIn, user: Me) -> JoinRequestOut:
    """Use an invite code: creates a join request that the owner or an admin approves."""
    return await service.join_by_code(user.id, body.code)


@router.get("/join-requests/mine", response_model=list[JoinRequestOut])
async def my_join_requests(user: Me) -> list[JoinRequestOut]:
    return await service.my_join_requests(user.id)


@router.delete("/join-requests/{request_id}", response_model=OkResponse)
async def cancel_join_request(request_id: int, user: Me) -> OkResponse:
    await service.cancel_my_request(user.id, request_id)
    return OkResponse()


@router.post("/personal", response_model=CircleOut)
async def personal(body: PersonalIn, user: Me) -> CircleOut:
    """«Моё»: my personal circle for my own expenses — returned if it exists, created otherwise."""
    return await service.personal_circle(user.id, body.currency, body.from_circle_id)


@router.post("", response_model=CircleOut, status_code=status.HTTP_201_CREATED)
async def create_circle(body: CircleCreateIn, user: Me) -> CircleOut:
    return await service.create_circle(user.id, body.name, body.currency)


@router.get("", response_model=list[CircleOut])
async def list_circles(user: Me) -> list[CircleOut]:
    return await service.list_my_circles(user.id)


@router.get("/{circle_id}", response_model=CircleOut)
async def get_circle(m: Member) -> CircleOut:
    return await service.get_my_circle(m.user_id, m.circle_id)


@router.patch("/{circle_id}", response_model=CircleOut)
async def update_circle(body: CircleUpdateIn, m: Owner) -> CircleOut:
    return await service.update_circle(m, body.model_dump(exclude_unset=True))


@router.delete("/{circle_id}", response_model=OkResponse)
async def archive_circle(m: Owner) -> OkResponse:
    await service.archive_circle(m)
    return OkResponse()


@router.post("/{circle_id}/leave", response_model=OkResponse)
async def leave_circle(m: Member) -> OkResponse:
    await service.leave_circle(m)
    return OkResponse()


@router.post("/{circle_id}/transfer-ownership", response_model=OkResponse)
async def transfer_ownership(body: TransferOwnershipIn, m: Owner) -> OkResponse:
    await service.transfer_my_ownership(m, body.user_id)
    return OkResponse()


# --- members -----------------------------------------------------------------


@router.get("/{circle_id}/members", response_model=list[MemberOut])
async def list_members(m: Member) -> list[MemberOut]:
    return await service.list_members(m)


@router.patch("/{circle_id}/members/{user_id}/permissions", response_model=OkResponse)
async def set_permissions(user_id: int, body: PermissionsIn, m: Owner) -> OkResponse:
    """Grant or revoke access to the circle's reports (owner only)."""
    await service.set_reports_permission(m, user_id, body.can_view_reports)
    return OkResponse()


@router.patch("/{circle_id}/members/{user_id}/role", response_model=OkResponse)
async def set_role(user_id: int, body: RoleIn, m: Owner) -> OkResponse:
    """Make a member an admin (can approve join requests) or back to a member."""
    await service.set_role(m, user_id, body.role)
    return OkResponse()


@router.post("/{circle_id}/members/{user_id}/block", response_model=OkResponse)
async def block_member(user_id: int, body: BlockIn, m: Owner) -> OkResponse:
    """Suspend a member until a date. Their items in progress go back to the shared list."""
    await service.block_member(m, user_id, body.until, body.reason)
    return OkResponse()


@router.delete("/{circle_id}/members/{user_id}/block", response_model=OkResponse)
async def unblock_member(user_id: int, m: Owner) -> OkResponse:
    await service.unblock_member(m, user_id)
    return OkResponse()


@router.delete("/{circle_id}/members/{user_id}", response_model=OkResponse)
async def remove_member(user_id: int, m: Owner) -> OkResponse:
    await service.remove_member(m, user_id)
    return OkResponse()


# --- invites and join requests ----------------------------------------------


@router.post("/{circle_id}/invites", response_model=InviteOut, status_code=status.HTTP_201_CREATED)
async def create_invite(body: InviteCreateIn, m: Member) -> InviteOut:
    return await service.create_invite(m, body.expires_in_hours, body.max_uses)


@router.get("/{circle_id}/invites", response_model=list[InviteOut])
async def list_invites(m: Member) -> list[InviteOut]:
    return await service.list_invites(m)


@router.delete("/{circle_id}/invites/{invite_id}", response_model=OkResponse)
async def revoke_invite(invite_id: int, m: Member) -> OkResponse:
    await service.revoke_invite(m, invite_id)
    return OkResponse()


@router.get("/{circle_id}/join-requests", response_model=list[JoinRequestOut])
async def list_join_requests(
    m: Manager, status_: Annotated[Literal["pending", "approved", "rejected"], Query(alias="status")] = "pending"
) -> list[JoinRequestOut]:
    return await service.list_join_requests(m, status_)


@router.post("/{circle_id}/join-requests/{request_id}/approve", response_model=JoinRequestOut)
async def approve_join_request(request_id: int, m: Manager) -> JoinRequestOut:
    return await service.decide_join_request(m, request_id, approve=True)


@router.post("/{circle_id}/join-requests/{request_id}/reject", response_model=JoinRequestOut)
async def reject_join_request(request_id: int, m: Manager) -> JoinRequestOut:
    return await service.decide_join_request(m, request_id, approve=False)
