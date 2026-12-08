from datetime import datetime
from typing import Annotated

from fastapi import APIRouter, File, Query, UploadFile, status
from fastapi.responses import FileResponse, Response

from app.core.schemas import OkResponse, Page
from app.modules.circles.deps import Member, ReportsViewer
from app.modules.expenses import service
from app.modules.expenses.schemas import (
    BalancesOut,
    BudgetOut,
    CheckoutIn,
    CheckoutOut,
    ExpenseCreateIn,
    ExpenseOut,
    ReportSummary,
    SettlementIn,
)

router = APIRouter(prefix="/circles/{circle_id}", tags=["expenses"])


@router.post("/expenses/checkout", response_model=CheckoutOut, status_code=status.HTTP_201_CREATED)
async def checkout(body: CheckoutIn, m: Member) -> CheckoutOut:
    """Close a shopping trip: create the expense, mark bought items, return the rest to the shared list."""
    return await service.checkout(m, body)


@router.post("/expenses", response_model=ExpenseOut, status_code=status.HTTP_201_CREATED)
async def create_expense(body: ExpenseCreateIn, m: Member) -> ExpenseOut:
    """An expense without any items. Does not touch «Мой список»."""
    return await service.create_expense(m, body)


@router.get("/expenses", response_model=Page[ExpenseOut])
async def list_expenses(
    m: Member,
    date_from: datetime | None = None,
    date_to: datetime | None = None,
    cursor: int | None = None,
    limit: Annotated[int, Query(ge=1, le=100)] = 50,
) -> Page[ExpenseOut]:
    items, next_cursor = await service.list_expenses(
        m, date_from=date_from, date_to=date_to, cursor=cursor, limit=limit
    )
    return Page[ExpenseOut](items=items, next_cursor=next_cursor)


@router.get("/expenses/{expense_id}", response_model=ExpenseOut)
async def get_expense(expense_id: int, m: Member) -> ExpenseOut:
    return await service.get_expense(m, expense_id)


@router.delete("/expenses/{expense_id}", response_model=OkResponse)
async def delete_expense(expense_id: int, m: Member) -> OkResponse:
    await service.delete_expense(m, expense_id)
    return OkResponse()


@router.put("/expenses/{expense_id}/receipt", response_model=ExpenseOut)
async def upload_receipt(expense_id: int, m: Member, file: Annotated[UploadFile, File()]) -> ExpenseOut:
    return await service.upload_receipt(m, expense_id, file)


@router.get("/expenses/{expense_id}/receipt", response_class=FileResponse)
async def get_receipt(expense_id: int, m: Member) -> FileResponse:
    return FileResponse(await service.get_receipt_path(m, expense_id))


@router.get("/reports/summary", response_model=ReportSummary)
async def report_summary(
    m: ReportsViewer, date_from: datetime | None = None, date_to: datetime | None = None
) -> ReportSummary:
    """Spending of the circle for a period (default: last 30 days). Owner or members with report access."""
    return await service.report_summary(m, date_from, date_to)


@router.get("/reports/export.csv", response_class=Response)
async def export_csv(m: ReportsViewer, date_from: datetime | None = None, date_to: datetime | None = None) -> Response:
    content = await service.export_csv(m, date_from, date_to)
    return Response(
        content=content.encode("utf-8"),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="expenses_circle_{m.circle_id}.csv"'},
    )


@router.get("/budget", response_model=BudgetOut)
async def budget(m: ReportsViewer) -> BudgetOut:
    """Budget for the current month (local time) and how much is already spent."""
    return await service.budget_status(m)


@router.get("/balances", response_model=BalancesOut)
async def balances(m: Member) -> BalancesOut:
    """Who owes whom for shared expenses (when the owner turned it on)."""
    return await service.balances(m)


@router.post("/settlements", response_model=OkResponse, status_code=status.HTTP_201_CREATED)
async def add_settlement(body: SettlementIn, m: Member) -> OkResponse:
    """Record money handed over between members («я вернул», «мне вернули»)."""
    await service.add_settlement(m, body)
    return OkResponse()


@router.delete("/settlements/{settlement_id}", response_model=OkResponse)
async def delete_settlement(settlement_id: int, m: Member) -> OkResponse:
    await service.delete_settlement(m, settlement_id)
    return OkResponse()
