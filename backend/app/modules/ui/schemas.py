"""What the admin panel may change in the app's look, and how it is checked.

The body of a UI version is validated here before it is saved, so a broken value
never reaches the phones. Colours are design tokens of the app (``AppColors`` in
``mobile/lib/core/theme/app_theme.dart``); a version may set only some of them —
the app keeps its built-in value for the rest.
"""

from datetime import date
from typing import Annotated, Literal, Self
from urllib.parse import urlsplit

from pydantic import BaseModel, ConfigDict, Field, model_validator

from app.core.schemas import UtcDateTime

# Bumped when the app learns a new kind of setting.
# 1: theme. 2: «Обзор» from blocks. 3: bottom menu, banners on other screens, links, show conditions.
SCHEMA_VERSION = 3
# The first app schema that understands screens (older apps get the theme only).
SCREENS_SINCE = 2
# The first app schema that understands what stage 4 added (older apps get a trimmed bundle).
NAV_SINCE = 3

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


class Gradient(_Strict):
    """A two-colour linear gradient. Angle as in CSS: 0 = bottom to top, 90 = left to right."""

    from_: HexColor = Field(alias="from")
    to: HexColor
    angle: int = Field(default=135, ge=0, le=359)

    model_config = ConfigDict(extra="forbid", populate_by_name=True)


# Colours that may be a gradient instead of one colour. The plain colour stays as well:
# an older app shows it, and the contrast checks use it.
GradientToken = Literal["hero"]


class ThemeGradients(_Strict):
    light: dict[GradientToken, Gradient] = Field(default_factory=dict)
    dark: dict[GradientToken, Gradient] = Field(default_factory=dict)


class ThemeDoc(_Strict):
    font: FontName = "manrope"
    radius: ThemeRadius = Field(default_factory=ThemeRadius)
    colors: ThemeColors = Field(default_factory=ThemeColors)
    gradients: ThemeGradients = Field(default_factory=ThemeGradients)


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
    "info",
    "gift",
    "star",
    "chart",
    "wallet",
    "savings",
    "celebration",
    "warning",
    "income",
    "add",
    "list",
    "settings",
    "home",
    "group",
    "bag",
    "more",
    "link",
]
Domain = Annotated[str, Field(max_length=253, pattern=r"^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$")]
BlockId = Annotated[str, Field(pattern=r"^[a-z0-9_-]{1,32}$")]
ShortText = Annotated[str, Field(min_length=1, max_length=120)]
LongText = Annotated[str, Field(min_length=1, max_length=300)]


class NavigateAction(_Strict):
    type: Literal["navigate"]
    route: Route


class SheetAction(_Strict):
    type: Literal["sheet"]
    name: SheetName


class OpenUrlAction(_Strict):
    """Opens an https page in the browser. Its domain must be in ``link_domains`` of the version."""

    type: Literal["open_url"]
    url: Annotated[str, Field(pattern=r"^https://[^\s]+$", max_length=500)]

    @property
    def host(self) -> str:
        return urlsplit(self.url).hostname or ""


Action = Annotated[NavigateAction | SheetAction | OpenUrlAction, Field(discriminator="type")]


class ShowWindow(_Strict):
    """Show the block only between these days (the phone's own date), both included."""

    from_: date | None = Field(default=None, alias="from")
    to: date | None = None
    # Who sees it (all of them by default). Roles are the person's role in the current circle.
    roles: list[Literal["owner", "admin", "member"]] | None = None
    circle_kinds: list[Literal["personal", "family"]] | None = None
    # Only people who signed up at most this many days ago.
    new_users_days: Annotated[int, Field(ge=1, le=365)] | None = None

    model_config = ConfigDict(extra="forbid", populate_by_name=True)

    @property
    def uses_conditions(self) -> bool:
        return self.roles is not None or self.circle_kinds is not None or self.new_users_days is not None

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
    # Own background instead of the tone's; the text turns light or dark to stay readable.
    gradient: Gradient | None = None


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


ScreenKey = Literal["personal_home", "shared_list_top", "reports_top"]


# Screens: «Обзор» in «Моё», and banner places at the top of «Список» (circles) and «Отчёты».
SLOT_SCREENS = ("shared_list_top", "reports_top")
SLOT_BLOCKS = {"banner", "text", "spacer"}

# --- bottom menu ------------------------------------------------------------------

TabKey = Literal["list", "my", "reports", "circle"]


class NavTab(_Strict):
    tab: TabKey
    label: Annotated[str, Field(min_length=1, max_length=16)]
    icon: IconName | None = None


class Nav(_Strict):
    """Bottom menu per kind of circle. A kind not set keeps the built-in menu."""

    personal: Annotated[list[NavTab], Field(min_length=2, max_length=3)] | None = None
    family: Annotated[list[NavTab], Field(min_length=2, max_length=4)] | None = None

    @model_validator(mode="after")
    def _check(self) -> Self:
        for kind, tabs in (("personal", self.personal), ("family", self.family)):
            if tabs is None:
                continue
            keys = [t.tab for t in tabs]
            if len(set(keys)) != len(keys):
                raise ValueError(f"{kind}: вкладка повторяется")
            if "list" not in keys:
                raise ValueError(f"{kind}: главная вкладка («list») обязательна")
            if kind == "personal" and "my" in keys:
                raise ValueError("personal: в «Моё» нет вкладки «Мой список»")
        return self


def _actions(body: "UiBody") -> list[Action]:
    found: list[Action] = []
    for screen in body.screens.values():
        found += [b.action for b in screen.blocks if getattr(b, "action", None) is not None]
        found += [f.action for f in screen.fab]
    return found


class UiBody(_Strict):
    """Everything one UI version sets: the theme and, optionally, screens and the bottom menu.

    A screen or menu that is not set keeps the app's built-in layout."""

    theme: ThemeDoc = Field(default_factory=ThemeDoc)
    screens: dict[ScreenKey, Screen] = Field(default_factory=dict)
    nav: Nav | None = None
    # Domains a banner or button may open (and their subdomains). Nothing else can be linked.
    link_domains: Annotated[list[Domain], Field(max_length=10)] = Field(default_factory=list)

    @model_validator(mode="after")
    def _check(self) -> Self:
        for key in SLOT_SCREENS:
            screen = self.screens.get(key)  # type: ignore[call-overload]
            if screen is None:
                continue
            if screen.fab:
                raise ValueError(f"{key}: здесь нет плавающих кнопок")
            bad = sorted({b.type for b in screen.blocks} - SLOT_BLOCKS)
            if bad:
                raise ValueError(f"{key}: здесь можно только баннер, текст и отступ, а не {', '.join(bad)}")
            if any(isinstance(getattr(b, "action", None), SheetAction) for b in screen.blocks):
                raise ValueError(f"{key}: шторки «Приход» и «Расход» открываются только с «Обзора» в «Моё»")
        for action in _actions(self):
            if isinstance(action, OpenUrlAction):
                host = action.host
                if not any(host == d or host.endswith("." + d) for d in self.link_domains):
                    raise ValueError(f"Домен {host} не в списке разрешённых ссылок")
        return self


class UiBundle(BaseModel):
    """What the app downloads: the published version (or the defaults)."""

    revision: int
    schema_version: int = Field(serialization_alias="schema")
    theme: ThemeDoc
    screens: dict[str, Screen] | None = None
    nav: Nav | None = None
    link_domains: list[str] | None = None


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
    # Only in the answer to a save or a publication: how many open apps were told at once
    # (phones in the background or without a live connection pick it up later).
    delivered: int | None = None


class UiMeta(BaseModel):
    """For the admin editor: the defaults built into the app and what can be chosen."""

    schema_version: int
    fonts: list[str]
    color_tokens: list[str]
    gradient_tokens: list[str] = Field(default_factory=list)
    defaults: dict[str, dict[str, str]]
    radius_defaults: ThemeRadius
    block_types: list[str]
    routes: list[str]
    sheets: list[str]
    tones: list[str]
    icons: list[str]
    screen_defaults: dict[str, dict]
    nav_defaults: dict[str, list[dict]]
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

# The bottom menu as the app draws it without the server.
DEFAULT_NAV = {
    "personal": [
        {"tab": "list", "label": "Обзор", "icon": "home"},
        {"tab": "reports", "label": "Отчёты", "icon": "chart"},
        {"tab": "circle", "label": "Ещё", "icon": "more"},
    ],
    "family": [
        {"tab": "list", "label": "Список", "icon": "list"},
        {"tab": "my", "label": "Мой список", "icon": "bag"},
        {"tab": "reports", "label": "Отчёты", "icon": "chart"},
        {"tab": "circle", "label": "Круг", "icon": "group"},
    ],
}
