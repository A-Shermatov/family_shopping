from collections.abc import Sequence
from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException


class AppError(Exception):
    """A business error with a stable machine-readable ``code`` for the client."""

    status_code = 400
    default_code = "bad_request"

    def __init__(self, message: str, code: str | None = None, details: dict[str, Any] | None = None) -> None:
        super().__init__(message)
        self.message = message
        self.code = code or self.default_code
        self.details = details or {}


class BadRequest(AppError):
    status_code = 400
    default_code = "bad_request"


class Unauthorized(AppError):
    status_code = 401
    default_code = "unauthorized"


class Forbidden(AppError):
    status_code = 403
    default_code = "forbidden"


class NotFound(AppError):
    status_code = 404
    default_code = "not_found"


class Conflict(AppError):
    status_code = 409
    default_code = "conflict"


class TooManyRequests(AppError):
    status_code = 429
    default_code = "too_many_requests"


# Every message the app may show is in Russian, also for checks the framework does itself.
FIELD_NAMES = {
    "amount": "Сумма",
    "price": "Цена",
    "unit_price": "Цена за единицу",
    "quantity": "Количество",
    "unit": "Единица",
    "title": "Название",
    "name": "Название",
    "note": "Заметка",
    "place": "Место",
    "phone": "Телефон",
    "email": "Почта",
    "password": "Пароль",
    "code": "Код",
    "currency": "Валюта",
    "spent_at": "Дата",
    "received_at": "Дата",
    "category_id": "Категория",
    "source_id": "Источник",
    "monthly_budget": "Бюджет",
    "limit": "Лимит",
    "display_name": "Имя",
    "comment": "Комментарий",
}

_MESSAGES = {
    "missing": "обязательное поле",
    "extra_forbidden": "лишнее поле",
    "greater_than": "должно быть больше {gt}",
    "greater_than_equal": "должно быть не меньше {ge}",
    "less_than": "должно быть меньше {lt}",
    "less_than_equal": "должно быть не больше {le}",
    "string_too_short": "слишком коротко: нужно хотя бы {min_length} симв.",
    "string_too_long": "слишком длинно: не больше {max_length} симв.",
    "too_short": "нужно хотя бы {min_length}",
    "too_long": "не больше {max_length}",
    "string_type": "нужен текст",
    "string_pattern_mismatch": "неверный формат",
    "int_type": "нужно целое число",
    "int_parsing": "нужно целое число",
    "int_from_float": "нужно целое число",
    "float_type": "нужно число",
    "float_parsing": "нужно число",
    "decimal_type": "нужно число",
    "decimal_parsing": "нужно число",
    "decimal_max_digits": "слишком большое число",
    "decimal_whole_digits": "слишком большое число",
    "decimal_max_places": "не больше {decimal_places} знаков после запятой",
    "finite_number": "нужно обычное число",
    "bool_type": "нужно «да» или «нет»",
    "bool_parsing": "нужно «да» или «нет»",
    "date_type": "неверная дата",
    "date_parsing": "неверная дата",
    "date_from_datetime_parsing": "неверная дата",
    "datetime_type": "неверные дата и время",
    "datetime_parsing": "неверные дата и время",
    "datetime_from_date_parsing": "неверные дата и время",
    "timezone_aware": "укажите часовой пояс",
    "literal_error": "допустимо: {expected}",
    "enum": "допустимо: {expected}",
    "list_type": "нужен список",
    "dict_type": "неверный формат данных",
    "model_type": "неверный формат данных",
    "model_attributes_type": "неверный формат данных",
    "json_invalid": "неверный JSON",
    "json_type": "неверный JSON",
    "url_parsing": "неверная ссылка",
    "url_scheme": "неверная ссылка",
    "url_type": "неверная ссылка",
    "uuid_parsing": "неверный идентификатор",
    "none_required": "поле должно быть пустым",
    "value_error": "{error}",
    "assertion_error": "{error}",
}

_HTTP_MESSAGES = {
    400: "Неверный запрос",
    401: "Войдите снова",
    403: "Нет доступа",
    404: "Не найдено",
    405: "Это действие здесь недоступно",
    409: "Конфликт с другими изменениями. Обновите и попробуйте снова",
    413: "Слишком большой файл",
    415: "Этот формат не поддерживается",
    429: "Слишком много запросов. Подождите немного",
}


def _plain(value: Any) -> str:
    text = str(value)
    for prefix in ("Value error, ", "Assertion failed, "):
        if text.startswith(prefix):
            return text[len(prefix) :]
    return text


def validation_message(err: dict[str, Any]) -> str:
    """One pydantic error in Russian, with the field's name when the app knows it: «Сумма: должно быть больше 0»."""
    ctx = {k: _plain(v).replace(" or ", " или ") for k, v in (err.get("ctx") or {}).items()}
    template = _MESSAGES.get(err.get("type", ""), "неверное значение")
    try:
        text = template.format(**ctx)
    except (KeyError, IndexError):
        text = "неверное значение"
    if err.get("type") in ("value_error", "assertion_error"):
        return text  # our own validators already speak for the whole request
    field = next((FIELD_NAMES[p] for p in reversed(_loc(err)) if isinstance(p, str) and p in FIELD_NAMES), None)
    return f"{field}: {text}" if field else text[:1].upper() + text[1:]


def _loc(err: dict[str, Any]) -> Sequence[Any]:
    return err.get("loc") or ()


def install_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(RequestValidationError)
    async def _validation_error(_: Request, exc: RequestValidationError) -> JSONResponse:
        errors = list(exc.errors())
        messages = [validation_message(e) for e in errors]
        # «detail» keeps FastAPI's shape (the admin panel shows where the error is), with the text in Russian.
        detail = [
            {"loc": list(_loc(e)), "type": e.get("type"), "msg": m} for e, m in zip(errors, messages, strict=True)
        ]
        return JSONResponse(
            status_code=422,
            content={
                "error": {
                    "code": "validation_error",
                    "message": messages[0] if messages else "Проверьте введённые данные",
                    "details": {"fields": detail},
                },
                "detail": detail,
            },
        )

    @app.exception_handler(StarletteHTTPException)
    async def _http_error(_: Request, exc: StarletteHTTPException) -> JSONResponse:
        message = _HTTP_MESSAGES.get(exc.status_code, f"Ошибка сервера ({exc.status_code})")
        return JSONResponse(
            status_code=exc.status_code,
            content={"error": {"code": f"http_{exc.status_code}", "message": message, "details": {}}},
            headers=getattr(exc, "headers", None),
        )

    @app.exception_handler(Exception)
    async def _unexpected(_: Request, exc: Exception) -> JSONResponse:
        return JSONResponse(
            status_code=500,
            content={"error": {"code": "internal", "message": "Ошибка на сервере. Попробуйте ещё раз", "details": {}}},
        )

    @app.exception_handler(AppError)
    async def _app_error(_: Request, exc: AppError) -> JSONResponse:
        headers = {"WWW-Authenticate": "Bearer"} if exc.status_code == 401 else None
        return JSONResponse(
            status_code=exc.status_code,
            content={"error": {"code": exc.code, "message": exc.message, "details": exc.details}},
            headers=headers,
        )
