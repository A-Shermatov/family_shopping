from typing import Annotated, Literal

from fastapi import APIRouter, Query, status

from app.core.schemas import OkResponse, Page
from app.modules.circles.deps import Manager, Member
from app.modules.items import service
from app.modules.items.schemas import (
    CategoryIn,
    CategoryOut,
    CategoryUpdateIn,
    ClaimOut,
    ItemBatchIn,
    ItemCreateIn,
    ItemIdsIn,
    ItemOut,
    ItemsSummaryOut,
    ItemUpdateIn,
    RecurringIn,
    RecurringOut,
    RecurringUpdateIn,
    SuggestionOut,
    SyncOut,
)

router = APIRouter(prefix="/circles/{circle_id}", tags=["items"])


@router.get("/categories", response_model=list[CategoryOut])
async def list_categories(m: Member) -> list[CategoryOut]:
    return await service.list_categories(m)


@router.post("/categories", response_model=CategoryOut, status_code=status.HTTP_201_CREATED)
async def create_category(body: CategoryIn, m: Member) -> CategoryOut:
    return await service.create_category(m, body.model_dump())


@router.patch("/categories/{category_id}", response_model=CategoryOut)
async def update_category(category_id: int, body: CategoryUpdateIn, m: Manager) -> CategoryOut:
    """Rename, recolour or set a monthly limit (in «Моё» you are the owner)."""
    return await service.update_category(m, category_id, body.model_dump(exclude_unset=True))


@router.delete("/categories/{category_id}", response_model=OkResponse)
async def archive_category(category_id: int, m: Manager) -> OkResponse:
    await service.archive_category(m, category_id)
    return OkResponse()


@router.get("/items", response_model=Page[ItemOut])
async def list_items(
    m: Member,
    status_: Annotated[
        list[Literal["open", "assigned", "purchased", "cancelled"]] | None, Query(alias="status")
    ] = None,
    mine: bool = False,
    item_type: Literal["product", "service"] | None = None,
    urgent: bool | None = None,
    cursor: int | None = None,
    limit: Annotated[int, Query(ge=1, le=200)] = 100,
) -> Page[ItemOut]:
    """Default: the shared list (open + taken). ``mine=true`` — «Мой список»."""
    statuses = list(status_) if status_ else ["open", "assigned"]
    items, next_cursor = await service.list_items(
        m, statuses=statuses, mine=mine, item_type=item_type, urgent=urgent, cursor=cursor, limit=limit
    )
    return Page[ItemOut](items=items, next_cursor=next_cursor)


@router.post("/seen", response_model=OkResponse)
async def mark_seen(m: Member) -> OkResponse:
    """The shared list was on screen: items added so far stop being «новые», and the
    «добавил(а)» notifications of this circle disappear from all of this person's phones."""
    await service.mark_seen(m)
    return OkResponse()


@router.post("/items", response_model=ItemOut, status_code=status.HTTP_201_CREATED)
async def create_item(body: ItemCreateIn, m: Member) -> ItemOut:
    return await service.create_item(m, body.model_dump())


@router.get("/items/suggestions", response_model=list[SuggestionOut])
async def suggestions(
    m: Member, q: Annotated[str | None, Query(max_length=100)] = None, limit: Annotated[int, Query(ge=1, le=50)] = 12
) -> list[SuggestionOut]:
    """«Часто покупаете»: what this circle adds most often (with the last quantity, unit and price)."""
    return await service.suggestions(m, q, limit)


@router.get("/items/summary", response_model=ItemsSummaryOut)
async def items_summary(m: Member) -> ItemsSummaryOut:
    """Totals of the shared list (how many to buy, urgent, their sum, taken, added today).

    The app loads the list itself page by page (``cursor``), so the header takes its numbers from here.
    """
    return await service.summary(m)


@router.get("/sync", response_model=SyncOut)
async def sync(m: Member) -> SyncOut:
    """Cheap change marker: the app polls it and reloads only when the version changes."""
    return SyncOut(version=await service.sync_version(m))


@router.get("/recurring", response_model=list[RecurringOut])
async def list_recurring(m: Member) -> list[RecurringOut]:
    return await service.list_recurring(m)


@router.post("/recurring", response_model=RecurringOut, status_code=status.HTTP_201_CREATED)
async def create_recurring(body: RecurringIn, m: Member) -> RecurringOut:
    """Repeat a purchase or a payment every N days / weeks / months."""
    return await service.create_recurring(m, body.model_dump())


@router.patch("/recurring/{rule_id}", response_model=RecurringOut)
async def update_recurring(rule_id: int, body: RecurringUpdateIn, m: Member) -> RecurringOut:
    return await service.update_recurring(m, rule_id, body.model_dump(exclude_unset=True))


@router.delete("/recurring/{rule_id}", response_model=OkResponse)
async def delete_recurring(rule_id: int, m: Member) -> OkResponse:
    await service.delete_recurring(m, rule_id)
    return OkResponse()


@router.post("/items/batch", response_model=list[ItemOut], status_code=status.HTTP_201_CREATED)
async def create_items(body: ItemBatchIn, m: Member) -> list[ItemOut]:
    """Add several items at once — one transaction, one push for urgent ones."""
    return await service.create_items(m, [i.model_dump() for i in body.items])


@router.get("/items/{item_id}", response_model=ItemOut)
async def get_item(item_id: int, m: Member) -> ItemOut:
    return await service.get_item(m, item_id)


@router.patch("/items/{item_id}", response_model=ItemOut)
async def update_item(item_id: int, body: ItemUpdateIn, m: Member) -> ItemOut:
    return await service.update_item(m, item_id, body.model_dump(exclude_unset=True))


@router.delete("/items/{item_id}", response_model=OkResponse)
async def cancel_item(item_id: int, m: Member) -> OkResponse:
    await service.cancel_item(m, item_id)
    return OkResponse()


@router.post("/items/claim", response_model=ClaimOut)
async def claim(body: ItemIdsIn, m: Member) -> ClaimOut:
    """Take selected items into work. Items someone else already took come back in ``unavailable``."""
    return await service.claim(m, body.item_ids)


@router.post("/items/claim-all", response_model=ClaimOut)
async def claim_all(m: Member) -> ClaimOut:
    return await service.claim(m, None)


@router.post("/items/release", response_model=list[ItemOut])
async def release(body: ItemIdsIn, m: Member) -> list[ItemOut]:
    return await service.release(m, body.item_ids)
