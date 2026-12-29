from datetime import date
from decimal import ROUND_HALF_UP, Decimal
from typing import Annotated, Literal

from pydantic import Field, model_validator

from app.core.schemas import ApiModel, Money, PositiveMoney, SignedMoney, UtcDateTime
from app.modules.items.schemas import CategoryOut
from app.modules.users.schemas import PersonRef

Quantity = Annotated[Decimal, Field(gt=0, max_digits=10, decimal_places=3)]


def line_total(unit_price: Decimal, quantity: Decimal | None) -> Decimal:
    """Quantity × price per unit (one unit when no quantity), rounded to kopecks."""
    return (unit_price * (quantity or Decimal(1))).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


class _BoughtLine(ApiModel):
    """How much was bought and at what price. ``price`` is the sum for the line.

    With ``unit_price`` and no ``price`` the sum is quantity × unit price.
    """

    price: Money | None = Field(default=None, description="Сумма за строку")
    quantity: Quantity | None = Field(default=None, description="Сколько купили")
    unit: str | None = Field(default=None, max_length=20)
    unit_price: Money | None = Field(default=None, description="Цена за единицу")

    @model_validator(mode="after")
    def _sum_from_unit_price(self) -> "_BoughtLine":
        if self.unit is not None:
            self.unit = self.unit.strip() or None
        if self.price is None and self.unit_price is not None:
            self.price = line_total(self.unit_price, self.quantity)
        return self


class PurchasedItemIn(_BoughtLine):
    item_id: int
    shared: bool | None = Field(
        default=None, description="Делить в круге; по умолчанию — да, кроме «себе» (и если shared=false у покупки)"
    )
    rest: Literal["close", "keep"] = Field(
        default="close",
        description="Куплено меньше, чем просили: close — закрыть позицию, keep — остаток вернуть в список",
    )
    category_id: int | None = Field(
        default=None,
        description="Своя категория товара. Передана — заменяет прежнюю (null — убрать). "
        "Товары без своей категории попадают в отчётах в категорию чека",
    )

    @property
    def category_given(self) -> bool:
        return "category_id" in self.model_fields_set

    def bought(self) -> dict:
        """What the items module needs to mark the line bought."""
        return self.model_dump(include={"item_id", "price", "quantity", "unit", "unit_price", "rest"})


class ExtraItemIn(_BoughtLine):
    """Something bought without a request («купил без заявки»)."""

    title: str = Field(min_length=1, max_length=200)
    item_type: Literal["product", "service"] = "product"
    category_id: int | None = None
    shared: bool | None = None


class CheckoutIn(ApiModel):
    purchased: list[PurchasedItemIn] = Field(default_factory=list, max_length=200)
    extra_items: list[ExtraItemIn] = Field(default_factory=list, max_length=100)
    amount: Money | None = Field(
        default=None,
        description="Сумма по чеку. Без неё — сумма цен позиций. 0 — достались даром (подарили, оплатил другой)",
    )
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
    amount: Money | None = Field(default=None, description="Сумма по чеку для этого круга; 0 — достались даром")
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
    quantity: Decimal | None = None
    unit: str | None = None
    unit_price: Money | None = None
    category: CategoryOut | None = None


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


class PurchaseRowOut(ApiModel):
    """One line of «что купили»: a bought item, an expense without items, or the rest of a receipt."""

    kind: Literal["item", "expense", "rest"] = Field(
        description="item — позиция; expense — расход без позиций; rest — часть чека, не разнесённая по позициям"
    )
    expense_id: int
    item_id: int | None
    title: str
    item_type: Literal["product", "service"] | None
    source: Literal["request", "personal", "unplanned"] | None
    quantity: Decimal | None
    unit: str | None
    unit_price: Money | None
    amount: Money | None = Field(description="null — цена позиции не указана (она входит в «остаток чека»)")
    category: CategoryOut | None
    paid_by: PersonRef | None
    spent_at: UtcDateTime
    place: str | None
    shared: bool


class PurchasesOut(ApiModel):
    date_from: UtcDateTime
    date_to: UtcDateTime
    currency: str
    total: Money = Field(description="Сумма показанных строк")
    count: int = Field(description="Сколько строк")
    unpriced: int = Field(description="Позиции без цены")
    truncated: bool = Field(description="Покупок за период больше, чем можно разобрать за раз: сузьте период")
    items: list[PurchaseRowOut] = Field(description="Строки страницы: с offset, не больше limit")
    next_offset: int | None = Field(default=None, description="offset следующей страницы; null — это последняя")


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
