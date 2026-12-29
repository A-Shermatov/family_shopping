from datetime import datetime
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, File, Query, UploadFile, status
from fastapi.responses import FileResponse, Response

from app.core.schemas import OkResponse, Page
from app.modules.auth.deps import CurrentUser, get_current_user
from app.modules.circles.deps import Member, ReportsViewer
from app.modules.expenses import service
from app.modules.expenses.schemas import (
    BalancesOut,
    BudgetOut,
    CheckoutIn,
    CheckoutOut,
    ExpenseCreateIn,
    ExpenseOut,
    MultiCheckoutIn,
    MultiCheckoutOut,
    PurchasesOut,
    QuickButtonIn,
    QuickButtonOut,
    QuickButtonUpdateIn,
    QuickUseIn,
    ReportSummary,
    SettlementIn,
    SpendingOut,
)

router = APIRouter(prefix="/circles/{circle_id}", tags=["expenses"])
me_router = APIRouter(prefix="/me", tags=["expenses"])
Me = Annotated[CurrentUser, Depends(get_current_user)]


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


@router.get("/reports/purchases", response_model=PurchasesOut)
async def report_purchases(
    m: Member,
    date_from: datetime | None = None,
    date_to: datetime | None = None,
    category_id: int | None = None,
    uncategorized: bool = False,
    paid_by: int | None = None,
    item_type: Literal["product", "service"] | None = None,
    q: Annotated[str | None, Query(max_length=100)] = None,
    offset: Annotated[int, Query(ge=0)] = 0,
    limit: Annotated[int | None, Query(ge=1, le=1000)] = None,
) -> PurchasesOut:
    """Everything bought in a period, line by line (default: last 30 days).

    Filters: a category (or ``uncategorized``), who paid, goods or services, words in the title.
    Without report access only what I paid for. Page by page with ``offset`` and ``limit``
    (no limit — all rows at once); the totals are always of all matching rows.
    """
    return await service.purchases(
        m,
        date_from=date_from,
        date_to=date_to,
        category_id=category_id,
        uncategorized=uncategorized,
        paid_by=paid_by,
        item_type=item_type,
        query=q,
        offset=offset,
        limit=limit,
    )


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


@router.get("/quick-buttons", response_model=list[QuickButtonOut])
async def list_quick_buttons(m: Member) -> list[QuickButtonOut]:
    """My one-tap expenses in this circle («Обед · 25»)."""
    return await service.list_quick_buttons(m)


@router.post("/quick-buttons", response_model=QuickButtonOut, status_code=status.HTTP_201_CREATED)
async def create_quick_button(body: QuickButtonIn, m: Member) -> QuickButtonOut:
    return await service.create_quick_button(m, body)


@router.patch("/quick-buttons/{button_id}", response_model=QuickButtonOut)
async def update_quick_button(button_id: int, body: QuickButtonUpdateIn, m: Member) -> QuickButtonOut:
    return await service.update_quick_button(m, button_id, body.model_dump(exclude_unset=True))


@router.delete("/quick-buttons/{button_id}", response_model=OkResponse)
async def delete_quick_button(button_id: int, m: Member) -> OkResponse:
    await service.delete_quick_button(m, button_id)
    return OkResponse()


@router.post("/quick-buttons/{button_id}/use", response_model=ExpenseOut, status_code=status.HTTP_201_CREATED)
async def use_quick_button(button_id: int, m: Member, body: QuickUseIn | None = None) -> ExpenseOut:
    """Record the expense in one tap (optionally with another amount this time)."""
    return await service.use_quick_button(m, button_id, body or QuickUseIn())


@me_router.post("/checkout", response_model=MultiCheckoutOut, status_code=status.HTTP_201_CREATED)
async def checkout_many(body: MultiCheckoutIn, user: Me) -> MultiCheckoutOut:
    """«Мой список» из нескольких кругов: one trip, one expense per circle that bought something."""
    return await service.checkout_many(user, body)


@me_router.get("/spending", response_model=SpendingOut)
async def my_spending(
    user: Me, month: Annotated[str | None, Query(pattern=r"^\d{4}-(0[1-9]|1[0-2])$")] = None
) -> SpendingOut:
    """«Всё моё» for a month: «Моё» by category plus my part of every family circle."""
    return await service.my_spending(user.id, month)
