from datetime import datetime
from typing import Annotated

from fastapi import APIRouter, Query, status

from app.core.schemas import OkResponse, Page
from app.modules.circles.deps import Member
from app.modules.incomes import service
from app.modules.incomes.schemas import (
    BalanceOut,
    IncomeCreateIn,
    IncomeOut,
    IncomeSourceIn,
    IncomeSourceOut,
    IncomeSourceUpdateIn,
)

router = APIRouter(prefix="/circles/{circle_id}", tags=["incomes"])


@router.get("/income-sources", response_model=list[IncomeSourceOut])
async def list_sources(m: Member) -> list[IncomeSourceOut]:
    """«Моё» only: where money comes from (Зарплата, Подарок, Долг, Другое + your own)."""
    return await service.list_sources(m)


@router.post("/income-sources", response_model=IncomeSourceOut, status_code=status.HTTP_201_CREATED)
async def create_source(body: IncomeSourceIn, m: Member) -> IncomeSourceOut:
    return await service.create_source(m, body)


@router.patch("/income-sources/{source_id}", response_model=IncomeSourceOut)
async def update_source(source_id: int, body: IncomeSourceUpdateIn, m: Member) -> IncomeSourceOut:
    return await service.update_source(m, source_id, body.model_dump(exclude_unset=True))


@router.delete("/income-sources/{source_id}", response_model=OkResponse)
async def archive_source(source_id: int, m: Member) -> OkResponse:
    await service.archive_source(m, source_id)
    return OkResponse()


@router.post("/incomes", response_model=IncomeOut, status_code=status.HTTP_201_CREATED)
async def create_income(body: IncomeCreateIn, m: Member) -> IncomeOut:
    """«Моё» only: record money that came in."""
    return await service.create_income(m, body)


@router.get("/incomes", response_model=Page[IncomeOut])
async def list_incomes(
    m: Member,
    date_from: datetime | None = None,
    date_to: datetime | None = None,
    cursor: int | None = None,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
) -> Page[IncomeOut]:
    items, next_cursor = await service.list_incomes(m, date_from=date_from, date_to=date_to, cursor=cursor, limit=limit)
    return Page[IncomeOut](items=items, next_cursor=next_cursor)


@router.delete("/incomes/{income_id}", response_model=OkResponse)
async def delete_income(income_id: int, m: Member) -> OkResponse:
    await service.delete_income(m, income_id)
    return OkResponse()


@router.get("/balance", response_model=BalanceOut)
async def balance(
    m: Member, month: Annotated[str | None, Query(pattern=r"^\d{4}-(0[1-9]|1[0-2])$")] = None
) -> BalanceOut:
    """«Моё» only: what is left (all incomes − expenses since the first income) and the month's in/out."""
    return await service.balance(m, month)
