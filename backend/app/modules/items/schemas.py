from datetime import date
from decimal import Decimal
from typing import Literal

from pydantic import Field, model_validator

from app.core.schemas import ApiModel, Money, UtcDateTime
from app.modules.users.schemas import PersonRef

ItemType = Literal["product", "service"]
ItemStatus = Literal["open", "assigned", "purchased", "cancelled"]
ItemSource = Literal["request", "personal", "unplanned"]


class CategoryOut(ApiModel):
    id: int
    name: str
    item_type: Literal["product", "service", "both"]
    color: str | None
    icon: str | None
    monthly_limit: Money | None = None
    is_global: bool


class CategoryIn(ApiModel):
    name: str = Field(min_length=1, max_length=60)
    item_type: Literal["product", "service", "both"] = "both"
    color: str | None = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")
    icon: str | None = Field(default=None, max_length=32)
    monthly_limit: Money | None = Field(default=None, description="Лимит в месяц; предупреждение при 80% и 100%")


class CategoryUpdateIn(ApiModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    color: str | None = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")
    icon: str | None = Field(default=None, max_length=32)
    monthly_limit: Money | None = Field(default=None, description="null — без лимита")


class ItemCreateIn(ApiModel):
    title: str = Field(min_length=1, max_length=200)
    item_type: ItemType = "product"
    quantity: Decimal | None = Field(default=None, gt=0, max_digits=10, decimal_places=3)
    unit: str | None = Field(default=None, max_length=20)
    category_id: int | None = None
    note: str | None = Field(default=None, max_length=500)
    is_urgent: bool = False
    price: Money | None = Field(default=None, description="Сумма за всю позицию")
    unit_price: Money | None = Field(
        default=None, description="Цена за единицу; если указана, сумма = количество × цена за единицу"
    )
    preferred_place: str | None = Field(default=None, max_length=120)
    personal: bool = Field(default=False, description="True — «себе в список»: сразу в моём списке, купить самому")


class ItemBatchIn(ApiModel):
    """Several items at once («добавить списком»)."""

    items: list[ItemCreateIn] = Field(min_length=1, max_length=50)


class ItemUpdateIn(ApiModel):
    title: str | None = Field(default=None, min_length=1, max_length=200)
    item_type: ItemType | None = None
    quantity: Decimal | None = Field(default=None, gt=0, max_digits=10, decimal_places=3)
    unit: str | None = Field(default=None, max_length=20)
    category_id: int | None = None
    note: str | None = Field(default=None, max_length=500)
    is_urgent: bool | None = None
    price: Money | None = None
    unit_price: Money | None = None
    preferred_place: str | None = Field(default=None, max_length=120)


class ItemOut(ApiModel):
    id: int
    title: str
    item_type: ItemType
    quantity: Decimal | None
    unit: str | None
    category: CategoryOut | None
    note: str | None
    is_urgent: bool
    price: Money | None
    unit_price: Money | None
    preferred_place: str | None
    source: ItemSource
    status: ItemStatus
    created_by: PersonRef | None
    assignee: PersonRef | None
    assigned_at: UtcDateTime | None
    carry_over_count: int
    purchased_at: UtcDateTime | None
    created_at: UtcDateTime
    can_edit: bool
    is_new: bool = Field(
        default=False, description="Добавил кто-то другой после того, как вы последний раз открывали общий список"
    )


class ItemsSummaryOut(ApiModel):
    """Totals of the shared list, for the header while the list itself loads page by page."""

    open: int = Field(description="Нужно купить")
    urgent: int = Field(description="Из них срочных")
    open_sum: Money = Field(description="Сумма цен того, что нужно купить")
    taken: int = Field(description="Уже взяли (без моих хотелок)")
    added_today: int = Field(description="Добавили сегодня (по местному времени)")


class ItemIdsIn(ApiModel):
    item_ids: list[int] = Field(min_length=1, max_length=200)

    @model_validator(mode="after")
    def _dedupe(self) -> "ItemIdsIn":
        self.item_ids = sorted(set(self.item_ids))
        return self


class UnavailableItem(ApiModel):
    id: int
    reason: Literal["not_found", "already_taken", "purchased", "cancelled"]
    assignee: PersonRef | None = None


class ClaimOut(ApiModel):
    claimed: list[ItemOut]
    unavailable: list[UnavailableItem]


class SuggestionOut(ApiModel):
    title: str
    item_type: ItemType
    quantity: Decimal | None
    unit: str | None
    category_id: int | None
    price: Money | None
    unit_price: Money | None
    preferred_place: str | None
    times: int = Field(description="Сколько раз добавляли")
    in_list: bool = Field(description="Уже есть в списке")


Period = Literal["day", "week", "month"]


class RecurringIn(ApiModel):
    title: str = Field(min_length=1, max_length=200)
    item_type: ItemType = "product"
    quantity: Decimal | None = Field(default=None, gt=0, max_digits=10, decimal_places=3)
    unit: str | None = Field(default=None, max_length=20)
    category_id: int | None = None
    note: str | None = Field(default=None, max_length=500)
    price: Money | None = None
    unit_price: Money | None = None
    preferred_place: str | None = Field(default=None, max_length=120)
    personal: bool = False
    period: Period
    every_n: int = Field(default=1, ge=1, le=365)
    start_on: date | None = Field(default=None, description="Первый раз; по умолчанию — сегодня")
    create_now: bool = Field(default=True, description="Сразу добавить позицию в список")


class RecurringUpdateIn(ApiModel):
    title: str | None = Field(default=None, min_length=1, max_length=200)
    quantity: Decimal | None = Field(default=None, gt=0, max_digits=10, decimal_places=3)
    unit: str | None = Field(default=None, max_length=20)
    price: Money | None = None
    unit_price: Money | None = None
    period: Period | None = None
    every_n: int | None = Field(default=None, ge=1, le=365)
    next_run_on: date | None = None
    is_active: bool | None = None


class RecurringOut(ApiModel):
    id: int
    title: str
    item_type: ItemType
    quantity: Decimal | None
    unit: str | None
    category: CategoryOut | None
    price: Money | None
    unit_price: Money | None
    preferred_place: str | None
    personal: bool
    period: Period
    every_n: int
    next_run_on: date
    is_active: bool
    created_by: PersonRef | None
    can_edit: bool


class SyncOut(ApiModel):
    version: str = Field(description="Меняется при любом изменении списка, расходов или участников")
