from decimal import Decimal
from typing import Literal

from pydantic import Field, model_validator

from app.core.schemas import ApiModel, Money, PositiveMoney, UtcDateTime
from app.modules.items.schemas import CategoryOut
from app.modules.users.schemas import PersonRef


class PurchasedItemIn(ApiModel):
    item_id: int
    price: Money | None = None


class ExtraItemIn(ApiModel):
    """Something bought without a request («купил без заявки»)."""

    title: str = Field(min_length=1, max_length=200)
    item_type: Literal["product", "service"] = "product"
    quantity: Decimal | None = Field(default=None, gt=0, max_digits=10, decimal_places=3)
    unit: str | None = Field(default=None, max_length=20)
    category_id: int | None = None
    price: Money | None = None


class CheckoutIn(ApiModel):
    purchased: list[PurchasedItemIn] = Field(default_factory=list, max_length=200)
    extra_items: list[ExtraItemIn] = Field(default_factory=list, max_length=100)
    amount: PositiveMoney | None = Field(default=None, description="Сумма по чеку. Если не указана — сумма цен позиций")
    spent_at: UtcDateTime | None = None
    place: str | None = Field(default=None, max_length=120)
    category_id: int | None = None
    title: str | None = Field(default=None, max_length=200)
    note: str | None = Field(default=None, max_length=500)
    return_unpurchased: bool = Field(
        default=True, description="Вернуть неотмеченные позиции из «моего списка» в общий список (с пометкой переноса)"
    )

    @model_validator(mode="after")
    def _not_empty(self) -> "CheckoutIn":
        if not self.purchased and not self.extra_items and self.amount is None:
            raise ValueError("Укажите купленные позиции или сумму")
        ids = [p.item_id for p in self.purchased]
        if len(ids) != len(set(ids)):
            raise ValueError("Позиции в purchased повторяются")
        return self


class ExpenseCreateIn(ApiModel):
    """A standalone expense with no items (e.g. a quick payment)."""

    amount: PositiveMoney
    spent_at: UtcDateTime | None = None
    place: str | None = Field(default=None, max_length=120)
    category_id: int | None = None
    title: str | None = Field(default=None, max_length=200)
    note: str | None = Field(default=None, max_length=500)


class ExpenseLineOut(ApiModel):
    item_id: int
    title: str
    item_type: Literal["product", "service"]
    source: Literal["request", "personal", "unplanned"]
    amount: Money | None


class ExpenseOut(ApiModel):
    id: int
    amount: Money
    currency: str
    title: str | None
    place: str | None
    category: CategoryOut | None
    paid_by: PersonRef | None
    spent_at: UtcDateTime
    note: str | None
    has_receipt: bool
    lines: list[ExpenseLineOut]
    created_at: UtcDateTime


class CheckoutOut(ApiModel):
    expense: ExpenseOut
    returned_item_ids: list[int]
    kept_personal_item_ids: list[int]


class Amount(ApiModel):
    total: Money
    count: int


class CategoryTotal(Amount):
    category_id: int | None
    name: str
    color: str | None


class MemberTotal(Amount):
    user: PersonRef | None


class PlaceTotal(Amount):
    place: str


class TypeSplit(ApiModel):
    product: Money
    service: Money
    unspecified: Money


class ReportSummary(ApiModel):
    date_from: UtcDateTime
    date_to: UtcDateTime
    currency: str
    total: Money
    count: int
    by_type: TypeSplit
    by_category: list[CategoryTotal]
    by_member: list[MemberTotal]
    by_place: list[PlaceTotal]
