"""What the admin panel may change in the app's look, and how it is checked.

The body of a UI version is validated here before it is saved, so a broken value
never reaches the phones. Colours are design tokens of the app (``AppColors`` in
``mobile/lib/core/theme/app_theme.dart``); a version may set only some of them —
the app keeps its built-in value for the rest.
"""

from datetime import date
from typing import Annotated, Literal, Self

from pydantic import BaseModel, ConfigDict, Field, model_validator

from app.core.schemas import UtcDateTime

# Bumped when the app learns a new kind of setting. 1: theme. 2: screens from blocks.
SCHEMA_VERSION = 2
# The first app schema that understands screens (older apps get the theme only).
SCREENS_SINCE = 2

ColorToken = Literal[
    "bg",
    "card",
    "sunk",
    "line",
    "text",
    "muted",
    "acc",
    "accFg",
    "accSoft",
    "accInk",
    "warn",
    "warnInk",
    "warnDot",
    "carry",
    "carryInk",
    "danger",
    "dangerSoft",
    "hero",
    "heroFg",
    "heroMuted",
    "heroChip",
    "scrim",
    "shadow",
]

# #RRGGBB, or #RRGGBBAA with transparency (CSS order: alpha last).
HexColor = Annotated[str, Field(pattern=r"^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$")]

# Google Fonts the app can load (package google_fonts), all with Cyrillic.
FontName = Literal["manrope", "inter", "nunito", "rubik", "montserrat", "open_sans", "roboto"]

Radius = Annotated[int, Field(ge=0, le=40)]


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class ThemeColors(_Strict):
    light: dict[ColorToken, HexColor] = Field(default_factory=dict)
    dark: dict[ColorToken, HexColor] = Field(default_factory=dict)


class ThemeRadius(_Strict):
    card: Radius = 20
    field: Radius = 14
    button: Radius = 18
    sheet: Radius = 30


class ThemeDoc(_Strict):
    font: FontName = "manrope"
    radius: ThemeRadius = Field(default_factory=ThemeRadius)
    colors: ThemeColors = Field(default_factory=ThemeColors)


# --- screens from blocks ---------------------------------------------------------
#
# A screen is a list of blocks the app already has (balance card, feed, …) plus a
# few simple ones (banner, text, spacer). The server decides which blocks show, in
# what order and with what words; the data inside them still comes from the app.

# Routes and bottom sheets an action may open (whitelists: nothing else can be reached).
Route = Literal["/list", "/my", "/reports", "/circle", "/settings"]
SheetName = Literal["income", "quick_expense"]
Tone = Literal["accent", "warn", "carry", "danger", "neutral"]
IconName = Literal[
    "info", "gift", "star", "chart", "wallet", "savings", "celebration", "warning", "income", "add", "list", "settings"
]
BlockId = Annotated[str, Field(pattern=r"^[a-z0-9_-]{1,32}$")]
ShortText = Annotated[str, Field(min_length=1, max_length=120)]
LongText = Annotated[str, Field(min_length=1, max_length=300)]


class NavigateAction(_Strict):
    type: Literal["navigate"]
    route: Route


class SheetAction(_Strict):
    type: Literal["sheet"]
    name: SheetName


Action = Annotated[NavigateAction | SheetAction, Field(discriminator="type")]


class ShowWindow(_Strict):
    """Show the block only between these days (the phone's own date), both included."""

    from_: date | None = Field(default=None, alias="from")
    to: date | None = None

    model_config = ConfigDict(extra="forbid", populate_by_name=True)

    @model_validator(mode="after")
    def _order(self) -> Self:
        if self.from_ and self.to and self.from_ > self.to:
            raise ValueError("«from» позже «to»")
        return self


class _Block(_Strict):
    id: BlockId
    show: ShowWindow | None = None


class CircleHeaderBlock(_Block):
    type: Literal["circle_header"]


class MonthSpendingProps(_Strict):
    show_budget: bool = True
    show_chips: bool = True


class MonthSpendingBlock(_Block):
    type: Literal["month_spending"]
    props: MonthSpendingProps = Field(default_factory=MonthSpendingProps)


class BalanceCardBlock(_Block):
    type: Literal["balance_card"]


class QuickButtonsBlock(_Block):
    type: Literal["quick_buttons"]


class FeedProps(_Strict):
    limit: Annotated[int, Field(ge=1, le=60)] = 30


class FeedBlock(_Block):
    type: Literal["feed"]
    props: FeedProps = Field(default_factory=FeedProps)


class BannerProps(_Strict):
    title: ShortText
    text: LongText | None = None
    tone: Tone = "accent"
    icon: IconName | None = None
    dismissible: bool = True
    button: ShortText | None = Field(default=None, description="Подпись кнопки; без неё нажимается весь баннер")


class BannerBlock(_Block):
    type: Literal["banner"]
    props: BannerProps
    action: Action | None = None


class TextProps(_Strict):
    text: LongText
    style: Literal["title", "body", "muted"] = "body"


class TextBlock(_Block):
    type: Literal["text"]
    props: TextProps


class SpacerProps(_Strict):
    height: Annotated[int, Field(ge=0, le=64)] = 12


class SpacerBlock(_Block):
    type: Literal["spacer"]
    props: SpacerProps = Field(default_factory=SpacerProps)


Block = Annotated[
    CircleHeaderBlock
    | MonthSpendingBlock
    | BalanceCardBlock
    | QuickButtonsBlock
    | FeedBlock
    | BannerBlock
    | TextBlock
    | SpacerBlock,
    Field(discriminator="type"),
]

BLOCK_TYPES = [
    "circle_header",
    "month_spending",
    "balance_card",
    "quick_buttons",
    "feed",
    "banner",
    "text",
    "spacer",
]


class FabButton(_Strict):
    label: Annotated[str, Field(min_length=1, max_length=24)]
    icon: IconName | None = None
    style: Literal["primary", "secondary"] = "primary"
    action: Action


class Screen(_Strict):
    blocks: Annotated[list[Block], Field(max_length=30)]
    fab: Annotated[list[FabButton], Field(max_length=3)] = Field(default_factory=list)

    @model_validator(mode="after")
    def _unique_ids(self) -> Self:
        ids = [b.id for b in self.blocks]
        dup = sorted({i for i in ids if ids.count(i) > 1})
        if dup:
            raise ValueError(f"Повторяются id блоков: {', '.join(dup)}")
        return self


ScreenKey = Literal["personal_home"]


class UiBody(_Strict):
    """Everything one UI version sets: the theme and, optionally, screens.

    A screen that is not set keeps the app's built-in layout."""

    theme: ThemeDoc = Field(default_factory=ThemeDoc)
    screens: dict[ScreenKey, Screen] = Field(default_factory=dict)


class UiBundle(BaseModel):
    """What the app downloads: the published version (or the defaults)."""

    revision: int
    schema_version: int = Field(serialization_alias="schema")
    theme: ThemeDoc
    screens: dict[str, Screen] | None = None


# The «Обзор» screen of «Моё» as the app draws it today: what a new draft starts from.
DEFAULT_PERSONAL_HOME = {
    "blocks": [
        {"id": "header", "type": "circle_header"},
        {"id": "month", "type": "month_spending"},
        {"id": "balance", "type": "balance_card"},
        {"id": "quick", "type": "quick_buttons"},
        {"id": "feed", "type": "feed"},
    ],
    "fab": [
        {"label": "Приход", "icon": "income", "style": "secondary", "action": {"type": "sheet", "name": "income"}},
        {"label": "Расход", "icon": "add", "style": "primary", "action": {"type": "sheet", "name": "quick_expense"}},
    ],
}


class UiVersionIn(_Strict):
    body: UiBody
    note: Annotated[str | None, Field(max_length=200)] = None


class UiVersionOut(BaseModel):
    id: int
    status: Literal["draft", "published", "archived"]
    revision: int | None
    schema_version: int
    body: UiBody
    note: str | None
    created_by: int | None
    created_at: UtcDateTime
    updated_at: UtcDateTime
    published_by: int | None
    published_at: UtcDateTime | None


class UiMeta(BaseModel):
    """For the admin editor: the defaults built into the app and what can be chosen."""

    schema_version: int
    fonts: list[str]
    color_tokens: list[str]
    defaults: dict[str, dict[str, str]]
    radius_defaults: ThemeRadius
    block_types: list[str]
    routes: list[str]
    sheets: list[str]
    tones: list[str]
    icons: list[str]
    screen_defaults: dict[str, dict]
    json_schema: dict


# The app's built-in colours (keep in sync with AppColors.light / AppColors.dark).
DEFAULT_COLORS: dict[str, dict[str, str]] = {
    "light": {
        "bg": "#F2F5F1",
        "card": "#FFFFFF",
        "sunk": "#EEF2EE",
        "line": "#D6DED8",
        "text": "#16201A",
        "muted": "#5B6860",
        "acc": "#0F8A5F",
        "accFg": "#FFFFFF",
        "accSoft": "#DCF2E6",
        "accInk": "#0B6646",
        "warn": "#FFE8CF",
        "warnInk": "#8F4A00",
        "warnDot": "#F08A24",
        "carry": "#ECE9FF",
        "carryInk": "#4A3FC4",
        "danger": "#B3261E",
        "dangerSoft": "#FDE8E6",
        "hero": "#0F8A5F",
        "heroFg": "#FFFFFF",
        "heroMuted": "#CFF0DF",
        "heroChip": "#FFFFFF2E",
        "scrim": "#10181473",
        "shadow": "#16201A24",
    },
    "dark": {
        "bg": "#0E1411",
        "card": "#18201C",
        "sunk": "#222C27",
        "line": "#2E3A34",
        "text": "#EAF2ED",
        "muted": "#9CABA2",
        "acc": "#3DD68C",
        "accFg": "#06281A",
        "accSoft": "#16372A",
        "accInk": "#7FE6B3",
        "warn": "#3B2A14",
        "warnInk": "#FFC27A",
        "warnDot": "#F08A24",
        "carry": "#27244F",
        "carryInk": "#B9B2FF",
        "danger": "#FF8A80",
        "dangerSoft": "#3D1E1C",
        "hero": "#16372A",
        "heroFg": "#EAF2ED",
        "heroMuted": "#9FD9BC",
        "heroChip": "#FFFFFF1F",
        "scrim": "#00000099",
        "shadow": "#00000073",
    },
}
