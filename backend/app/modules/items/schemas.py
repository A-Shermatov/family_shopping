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
    is_global: bool


class CategoryIn(ApiModel):
    name: str = Field(min_length=1, max_length=60)
    item_type: Literal["product", "service", "both"] = "both"
    color: str | None = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")
    icon: str | None = Field(default=None, max_length=32)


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
