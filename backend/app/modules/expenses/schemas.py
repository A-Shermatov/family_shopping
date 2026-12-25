from datetime import date
from decimal import Decimal
from typing import Literal

from pydantic import Field, model_validator

from app.core.schemas import ApiModel, Money, PositiveMoney, SignedMoney, UtcDateTime
from app.modules.items.schemas import CategoryOut
from app.modules.users.schemas import PersonRef


class PurchasedItemIn(ApiModel):
    item_id: int
    price: Money | None = None
    shared: bool | None = Field(
        default=None, description="Делить в круге; по умолчанию — да, кроме «себе» (и если shared=false у покупки)"
    )


class ExtraItemIn(ApiModel):
    """Something bought without a request («купил без заявки»)."""

    title: str = Field(min_length=1, max_length=200)
    item_type: Literal["product", "service"] = "product"
    quantity: Decimal | None = Field(default=None, gt=0, max_digits=10, decimal_places=3)
    unit: str | None = Field(default=None, max_length=20)
    category_id: int | None = None
    price: Money | None = None
    shared: bool | None = None


class CheckoutIn(ApiModel):
    purchased: list[PurchasedItemIn] = Field(default_factory=list, max_length=200)
    extra_items: list[ExtraItemIn] = Field(default_factory=list, max_length=100)
    amount: PositiveMoney | None = Field(default=None, description="Сумма по чеку. Если не указана — сумма цен позиций")
    spent_at: UtcDateTime | None = None
    place: str | None = Field(default=None, max_length=120)
    category_id: int | None = None
    title: str | None = Field(default=None, max_length=200)
    note: str | None = Field(default=None, max_length=500)
    shared: bool = Field(default=True, description="Общий расход: делится поровну между участниками круга")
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


class CheckoutGroupIn(ApiModel):
    """What was bought for one circle in a trip that covers several («Мой список» из всех кругов)."""

    circle_id: int
    purchased: list[PurchasedItemIn] = Field(default_factory=list, max_length=200)
    extra_items: list[ExtraItemIn] = Field(
        default_factory=list, max_length=100, description="Купленное без заявки — записывается на этот круг"
    )
    amount: PositiveMoney | None = Field(default=None, description="Сумма по чеку для этого круга")
    category_id: int | None = None
    shared: bool = True


class MultiCheckoutIn(ApiModel):
    """One shopping trip over several circles. A group with nothing bought only returns its unticked items."""

    groups: list[CheckoutGroupIn] = Field(min_length=1, max_length=20)
    spent_at: UtcDateTime | None = None
    place: str | None = Field(default=None, max_length=120)
    title: str | None = Field(default=None, max_length=200)
    note: str | None = Field(default=None, max_length=500)
    return_unpurchased: bool = True

    @model_validator(mode="after")
    def _valid(self) -> "MultiCheckoutIn":
        circles = [g.circle_id for g in self.groups]
        if len(circles) != len(set(circles)):
            raise ValueError("Круги в groups повторяются")
        ids = [p.item_id for g in self.groups for p in g.purchased]
        if len(ids) != len(set(ids)):
            raise ValueError("Позиции в purchased повторяются")
        if not any(g.purchased or g.extra_items or g.amount is not None for g in self.groups):
            raise ValueError("Укажите купленные позиции или сумму")
        return self


class ExpenseCreateIn(ApiModel):
    """A standalone expense with no items (e.g. a quick payment)."""

    amount: PositiveMoney
    spent_at: UtcDateTime | None = None
    place: str | None = Field(default=None, max_length=120)
    category_id: int | None = None
    title: str | None = Field(default=None, max_length=200)
    note: str | None = Field(default=None, max_length=500)
    shared: bool = True


class ExpenseLineOut(ApiModel):
    item_id: int
    title: str
    item_type: Literal["product", "service"]
    source: Literal["request", "personal", "unplanned"]
    amount: Money | None
    shared: bool


class ExpenseOut(ApiModel):
    id: int
    circle_id: int
    amount: Money
    currency: str
    title: str | None
    place: str | None
    category: CategoryOut | None
    paid_by: PersonRef | None
    spent_at: UtcDateTime
    note: str | None
    has_receipt: bool
    is_shared: bool
    shared_amount: Money = Field(description="Часть суммы, которая делится поровну")
    lines: list[ExpenseLineOut]
    created_at: UtcDateTime


class CheckoutOut(ApiModel):
    expense: ExpenseOut
    returned_item_ids: list[int]
    kept_personal_item_ids: list[int]


class MultiCheckoutOut(ApiModel):
    expenses: list[ExpenseOut]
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


class BudgetOut(ApiModel):
    budget: Money | None
    spent: Money
    month_start: UtcDateTime
    month_end: UtcDateTime
    currency: str


class BalanceOut(ApiModel):
    user: PersonRef | None
    amount: SignedMoney = Field(description="> 0 — ему должны, < 0 — он должен")


class TransferOut(ApiModel):
    from_user: PersonRef | None
    to_user: PersonRef | None
    amount: Money


class SettlementIn(ApiModel):
    to_user_id: int
    from_user_id: int | None = Field(default=None, description="По умолчанию — я. Можно записать «мне вернули»")
    amount: PositiveMoney
    note: str | None = Field(default=None, max_length=255)


class SettlementOut(ApiModel):
    id: int
    from_user: PersonRef | None
    to_user: PersonRef | None
    amount: Money
    note: str | None
    created_at: UtcDateTime
    can_delete: bool


class BalancesOut(ApiModel):
    enabled: bool
    currency: str
    balances: list[BalanceOut]
    transfers: list[TransferOut] = Field(description="Как рассчитаться меньшим числом переводов")
    settlements: list[SettlementOut]


# --- quick buttons ---------------------------------------------------------------


class QuickButtonIn(ApiModel):
    title: str = Field(min_length=1, max_length=60)
    amount: PositiveMoney
    category_id: int | None = None


class QuickButtonUpdateIn(ApiModel):
    title: str | None = Field(default=None, min_length=1, max_length=60)
    amount: PositiveMoney | None = None
    category_id: int | None = None
    sort_order: int | None = None


class QuickButtonOut(ApiModel):
    id: int
    title: str
    amount: Money
    category_id: int | None
    sort_order: int


class QuickUseIn(ApiModel):
    amount: PositiveMoney | None = Field(default=None, description="Другая сумма на этот раз")
    note: str | None = Field(default=None, max_length=500)


# --- «всё моё» -------------------------------------------------------------------


class SpendingCategoryOut(ApiModel):
    category_id: int | None
    name: str
    icon: str | None
    color: str | None
    spent: Money
    limit: Money | None


class SpendingCircleOut(ApiModel):
    circle_id: int
    name: str
    share: Money = Field(description="Моя часть в этом круге")
    mode: Literal["share", "paid"] = Field(
        description="share — «кто кому должен» включён: моё + равная доля общего; paid — выключен: что я оплатил"
    )


class SpendingDayOut(ApiModel):
    day: date
    amount: Money


class SpendingOut(ApiModel):
    currency: str
    month: str = Field(description="YYYY-MM")
    total: Money
    own: Money = Field(description="Расходы в «Моё»")
    family_share: Money
    prev_total: Money
    categories: list[SpendingCategoryOut]
    family: list[SpendingCircleOut]
    days: list[SpendingDayOut]
