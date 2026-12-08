import phonenumbers

from app.core.config import get_settings
from app.core.errors import BadRequest


def normalize_phone(raw: str) -> str:
    """Parse a user-entered phone number and return it in E.164 (``+992901234567``).

    Numbers without a country code are read in ``DEFAULT_PHONE_REGION`` (TJ by default).
    """
    try:
        parsed = phonenumbers.parse(raw, get_settings().default_phone_region)
    except phonenumbers.NumberParseException as exc:
        raise BadRequest("Неверный номер телефона", code="phone_invalid") from exc
    if not phonenumbers.is_valid_number(parsed):
        raise BadRequest("Неверный номер телефона", code="phone_invalid")
    return phonenumbers.format_number(parsed, phonenumbers.PhoneNumberFormat.E164)


def mask_phone(phone: str) -> str:
    """+992901234567 -> +992 90 *** ** 67 (for logs and admin lists)."""
    if len(phone) < 8:
        return phone
    return f"{phone[:6]}***{phone[-2:]}"
