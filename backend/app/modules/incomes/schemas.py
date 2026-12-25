from pydantic import Field

from app.core.schemas import ApiModel, Money, PositiveMoney, SignedMoney, UtcDateTime


class IncomeSourceIn(ApiModel):
    name: str = Field(min_length=1, max_length=60)
    icon: str | None = Field(default=None, max_length=32)


class IncomeSourceUpdateIn(ApiModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    icon: str | None = Field(default=None, max_length=32)


class IncomeSourceOut(ApiModel):
    id: int
    name: str
    icon: str | None
    sort_order: int


class IncomeCreateIn(ApiModel):
    amount: PositiveMoney
    source_id: int | None = Field(default=None, description="Откуда: зарплата, подарок, долг…")
    title: str | None = Field(default=None, max_length=200)
    received_at: UtcDateTime | None = Field(default=None, description="По умолчанию — сейчас")
    note: str | None = Field(default=None, max_length=500)


class IncomeOut(ApiModel):
    id: int
    amount: Money
    currency: str
    title: str | None
    source: IncomeSourceOut | None
    received_at: UtcDateTime
    note: str | None
    created_at: UtcDateTime


class IncomeSourceTotal(ApiModel):
    source_id: int | None
    name: str
    icon: str | None
    amount: Money


class BalanceOut(ApiModel):
    """«Моё»: what is left = all money in minus everything I spent («Моё» + my family part) since the first income."""

    currency: str
    balance: SignedMoney = Field(
        description="Остаток: приход минус все мои расходы («Моё» и моя часть в семье) с первого прихода"
    )
    since: UtcDateTime | None = Field(description="Дата первого прихода; null — приходов ещё нет")
    month: str = Field(description="YYYY-MM")
    month_income: Money
    month_spent: Money = Field(description="Мои расходы за месяц: «Моё» и моя часть в семье")
    month_sources: list[IncomeSourceTotal]
