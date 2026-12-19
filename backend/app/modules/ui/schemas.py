"""What the admin panel may change in the app's look, and how it is checked.

The body of a UI version is validated here before it is saved, so a broken value
never reaches the phones. Colours are design tokens of the app (``AppColors`` in
``mobile/lib/core/theme/app_theme.dart``); a version may set only some of them —
the app keeps its built-in value for the rest.
"""

from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field

from app.core.schemas import UtcDateTime

# Bumped when the app learns a new kind of setting (stage 2 adds screens).
SCHEMA_VERSION = 1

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


class UiBody(_Strict):
    """Everything one UI version sets. Stage 1: the theme only."""

    theme: ThemeDoc = Field(default_factory=ThemeDoc)


class UiBundle(BaseModel):
    """What the app downloads: the published version (or the defaults)."""

    revision: int
    schema_version: int = Field(serialization_alias="schema")
    theme: ThemeDoc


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
