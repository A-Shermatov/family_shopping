"""Calendar helpers in the families' local time zone (settings.app_timezone)."""

from datetime import UTC, date, datetime, timedelta
from zoneinfo import ZoneInfo

from app.core.config import get_settings
from app.core.security import utcnow


def _tz() -> ZoneInfo:
    return ZoneInfo(get_settings().app_timezone)


def today() -> date:
    return utcnow().replace(tzinfo=UTC).astimezone(_tz()).date()


def day_bounds(now: datetime | None = None) -> tuple[datetime, datetime]:
    """[start, end) of the current local day as naive UTC datetimes."""
    local = (now or utcnow()).replace(tzinfo=UTC).astimezone(_tz())
    start = local.replace(hour=0, minute=0, second=0, microsecond=0)
    end = start + timedelta(days=1)
    return (
        start.astimezone(UTC).replace(tzinfo=None),
        end.astimezone(UTC).replace(tzinfo=None),
    )


def month_bounds(now: datetime | None = None) -> tuple[datetime, datetime]:
    """[start, end) of the current local month as naive UTC datetimes."""
    local = (now or utcnow()).replace(tzinfo=UTC).astimezone(_tz())
    start = local.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    end = (start + timedelta(days=32)).replace(day=1)
    return (
        start.astimezone(UTC).replace(tzinfo=None),
        end.astimezone(UTC).replace(tzinfo=None),
    )


def month_bounds_of(year: int, month: int) -> tuple[datetime, datetime]:
    """[start, end) of a given local month as naive UTC datetimes."""
    start = datetime(year, month, 1, tzinfo=_tz())
    end = (start + timedelta(days=32)).replace(day=1)
    return (
        start.astimezone(UTC).replace(tzinfo=None),
        end.astimezone(UTC).replace(tzinfo=None),
    )


def local_date(moment: datetime) -> date:
    """Local calendar day of a naive UTC datetime."""
    return moment.replace(tzinfo=UTC).astimezone(_tz()).date()


def add_period(day: date, period: str, n: int) -> date:
    if period == "day":
        return day + timedelta(days=n)
    if period == "week":
        return day + timedelta(weeks=n)
    month = day.month - 1 + n
    year = day.year + month // 12
    month = month % 12 + 1
    # 31 Jan + 1 month -> 28/29 Feb
    for d in (day.day, 30, 29, 28):
        try:
            return date(year, month, min(day.day, d))
        except ValueError:
            continue
    raise ValueError(day)
