from typing import Annotated, Any, Literal

from fastapi import APIRouter, Depends, File, Query, Request, UploadFile

from app.core.request import client_ip
from app.core.schemas import OkResponse
from app.modules.auth.deps import CurrentUser, require_platform_admin
from app.modules.platform_admin import service
from app.modules.platform_admin.schemas import (
    AdminCircleOut,
    AdminUserDetail,
    AdminUserOut,
    AuditOut,
    BlockUserIn,
    BroadcastIn,
    BroadcastOut,
    GlobalCategoryIn,
    GlobalCategoryUpdate,
    ListResponse,
    PlatformStats,
    SetAdminIn,
    SettingsUpdate,
    TemporaryPasswordOut,
    TransferOwnerIn,
)
from app.modules.ui.schemas import UiImageOut, UiMeta, UiStatOut, UiVersionIn, UiVersionOut

router = APIRouter(prefix="/platform-admin", tags=["platform-admin"])
Admin = Annotated[CurrentUser, Depends(require_platform_admin)]
Limit = Annotated[int, Query(ge=1, le=200)]
Offset = Annotated[int, Query(ge=0)]


def ctx(admin: CurrentUser, request: Request) -> service.AdminContext:
    return service.AdminContext(admin.id, client_ip(request))


@router.get("/stats", response_model=PlatformStats)
async def stats(_: Admin, days: Annotated[int, Query(ge=1, le=365)] = 30) -> PlatformStats:
    return await service.stats(days)


# --- users -------------------------------------------------------------------


@router.get("/users", response_model=ListResponse[AdminUserOut])
async def list_users(
    _: Admin,
    q: Annotated[str | None, Query(max_length=100)] = None,
    status: Literal["active", "blocked", "admins"] | None = None,
    limit: Limit = 50,
    offset: Offset = 0,
) -> ListResponse[AdminUserOut]:
    items, total = await service.list_users(q, status, limit, offset)
    return ListResponse[AdminUserOut](items=items, total=total)


@router.get("/users/{user_id}", response_model=AdminUserDetail)
async def get_user(user_id: int, _: Admin) -> AdminUserDetail:
    return await service.get_user(user_id)


@router.post("/users/{user_id}/block", response_model=OkResponse)
async def block_user(user_id: int, body: BlockUserIn, admin: Admin, request: Request) -> OkResponse:
    await service.block_user(ctx(admin, request), user_id, body.reason)
    return OkResponse()


@router.post("/users/{user_id}/unblock", response_model=OkResponse)
async def unblock_user(user_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.unblock_user(ctx(admin, request), user_id)
    return OkResponse()


@router.post("/users/{user_id}/reset-sessions", response_model=OkResponse)
async def reset_sessions(user_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.reset_sessions(ctx(admin, request), user_id)
    return OkResponse()


@router.post("/users/{user_id}/reset-password", response_model=OkResponse)
async def reset_password(user_id: int, admin: Admin, request: Request) -> OkResponse:
    """Disables the current password and ends all sessions; the user restores access by SMS."""
    await service.reset_password(ctx(admin, request), user_id)
    return OkResponse()


@router.post("/users/{user_id}/temporary-password", response_model=TemporaryPasswordOut)
async def temporary_password(user_id: int, admin: Admin, request: Request) -> TemporaryPasswordOut:
    """Issue a one-off password (shown once) and end all the user's sessions."""
    return TemporaryPasswordOut(password=await service.temporary_password(ctx(admin, request), user_id))


@router.patch("/users/{user_id}/admin", response_model=OkResponse)
async def set_admin(user_id: int, body: SetAdminIn, admin: Admin, request: Request) -> OkResponse:
    await service.set_platform_admin(ctx(admin, request), user_id, body.is_platform_admin)
    return OkResponse()


# --- circles -----------------------------------------------------------------


@router.get("/circles", response_model=ListResponse[AdminCircleOut])
async def list_circles(
    _: Admin,
    q: Annotated[str | None, Query(max_length=100)] = None,
    archived: bool | None = None,
    limit: Limit = 50,
    offset: Offset = 0,
) -> ListResponse[AdminCircleOut]:
    items, total = await service.list_circles(q, archived, limit, offset)
    return ListResponse[AdminCircleOut](items=items, total=total)


@router.get("/circles/{circle_id}/members")
async def circle_members(circle_id: int, admin: Admin, request: Request) -> list[dict[str, Any]]:
    return await service.circle_members(ctx(admin, request), circle_id)


@router.post("/circles/{circle_id}/transfer-owner", response_model=OkResponse)
async def transfer_owner(circle_id: int, body: TransferOwnerIn, admin: Admin, request: Request) -> OkResponse:
    await service.transfer_owner(ctx(admin, request), circle_id, body.user_id)
    return OkResponse()


@router.post("/circles/{circle_id}/archive", response_model=OkResponse)
async def archive_circle(circle_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.set_circle_archived(ctx(admin, request), circle_id, True)
    return OkResponse()


@router.post("/circles/{circle_id}/unarchive", response_model=OkResponse)
async def unarchive_circle(circle_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.set_circle_archived(ctx(admin, request), circle_id, False)
    return OkResponse()


@router.delete("/circles/{circle_id}", response_model=OkResponse)
async def delete_circle(circle_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.delete_circle(ctx(admin, request), circle_id)
    return OkResponse()


# --- moderation --------------------------------------------------------------


@router.get("/categories")
async def list_categories(_: Admin) -> list[dict[str, Any]]:
    return await service.list_global_categories()


@router.post("/categories")
async def create_category(body: GlobalCategoryIn, admin: Admin, request: Request) -> dict[str, Any]:
    return await service.create_global_category(ctx(admin, request), body.model_dump())


@router.patch("/categories/{category_id}")
async def update_category(
    category_id: int, body: GlobalCategoryUpdate, admin: Admin, request: Request
) -> dict[str, Any]:
    return await service.update_global_category(ctx(admin, request), category_id, body.model_dump(exclude_none=True))


@router.delete("/items/{item_id}", response_model=OkResponse)
async def delete_item(item_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.delete_item(ctx(admin, request), item_id)
    return OkResponse()


@router.delete("/expenses/{expense_id}", response_model=OkResponse)
async def delete_expense(expense_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.delete_expense(ctx(admin, request), expense_id)
    return OkResponse()


@router.delete("/expenses/{expense_id}/receipt", response_model=OkResponse)
async def delete_receipt(expense_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.delete_receipt(ctx(admin, request), expense_id)
    return OkResponse()


# --- settings, broadcasts, audit ---------------------------------------------


@router.get("/settings")
async def get_settings(_: Admin) -> dict[str, Any]:
    return await service.get_settings()


@router.patch("/settings")
async def update_settings(body: SettingsUpdate, admin: Admin, request: Request) -> dict[str, Any]:
    return await service.update_settings(ctx(admin, request), body.model_dump(exclude_none=True))


@router.post("/broadcasts", response_model=BroadcastOut)
async def broadcast(body: BroadcastIn, admin: Admin, request: Request) -> BroadcastOut:
    queued = await service.broadcast(ctx(admin, request), body.title, body.body, body.segment)
    return BroadcastOut(queued=queued)


@router.get("/audit", response_model=ListResponse[AuditOut])
async def audit_log(
    _: Admin,
    target_type: Annotated[str | None, Query(max_length=32)] = None,
    limit: Limit = 50,
    offset: Offset = 0,
) -> ListResponse[AuditOut]:
    items, total = await service.audit_log(target_type, limit, offset)
    return ListResponse[AuditOut](items=items, total=total)


# --- app design (backend-driven UI) -------------------------------------------


@router.get("/ui/meta", response_model=UiMeta)
async def ui_meta(_: Admin) -> UiMeta:
    return service.ui_meta()


@router.get("/ui/preview-bundle")
async def ui_preview_bundle(_: Admin) -> dict[str, Any]:
    """The newest draft as the app would get it, for checking it on the admin's own phone."""
    return await service.ui_preview_bundle()


@router.get("/ui/versions", response_model=list[UiVersionOut])
async def ui_versions(_: Admin) -> list[UiVersionOut]:
    return await service.ui_versions()


@router.get("/ui/versions/{version_id}", response_model=UiVersionOut)
async def ui_version(version_id: int, _: Admin) -> UiVersionOut:
    return await service.ui_version(version_id)


@router.post("/ui/versions", response_model=UiVersionOut, status_code=201)
async def ui_create_draft(body: UiVersionIn, admin: Admin, request: Request) -> UiVersionOut:
    return await service.ui_create_draft(ctx(admin, request), body.body, body.note)


@router.put("/ui/versions/{version_id}", response_model=UiVersionOut)
async def ui_update_draft(version_id: int, body: UiVersionIn, admin: Admin, request: Request) -> UiVersionOut:
    return await service.ui_update_draft(ctx(admin, request), version_id, body.body, body.note)


@router.delete("/ui/versions/{version_id}", response_model=OkResponse)
async def ui_delete_draft(version_id: int, admin: Admin, request: Request) -> OkResponse:
    await service.ui_delete_draft(ctx(admin, request), version_id)
    return OkResponse()


@router.post("/ui/versions/{version_id}/publish", response_model=UiVersionOut)
async def ui_publish(version_id: int, admin: Admin, request: Request) -> UiVersionOut:
    return await service.ui_publish(ctx(admin, request), version_id)


@router.post("/ui/images", response_model=UiImageOut, status_code=201)
async def ui_upload_image(file: Annotated[UploadFile, File()], admin: Admin, request: Request) -> UiImageOut:
    return await service.ui_upload_image(ctx(admin, request), file)


@router.get("/ui/stats", response_model=list[UiStatOut])
async def ui_stats(admin: Admin, days: Annotated[int, Query(ge=1, le=365)] = 30) -> list[UiStatOut]:
    return await service.ui_stats(days)
