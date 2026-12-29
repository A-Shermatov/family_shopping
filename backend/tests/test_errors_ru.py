"""Every error the app shows is in Russian, also the checks FastAPI and pydantic do themselves."""

from app.core.errors import validation_message
from tests.conftest import circle_with_members


async def test_validation_errors_are_in_russian(make_user):
    me = await make_user()
    circle_id = await circle_with_members(me)
    r = await me.post(f"/circles/{circle_id}/expenses", json={"amount": "-5", "title": "Хлеб"})
    assert r.status_code == 422
    error = r.json()["error"]
    assert error["code"] == "validation_error"
    assert error["message"] == "Сумма: должно быть больше 0"
    # The admin panel still finds where it is.
    assert r.json()["detail"][0]["loc"][-1] == "amount"

    r = await me.post(f"/circles/{circle_id}/expenses", json={"amount": "abc"})
    assert r.json()["error"]["message"] == "Сумма: нужно число"

    # Our own checks lose pydantic's English prefix.
    r = await me.post(f"/circles/{circle_id}/expenses/checkout", json={})
    assert r.status_code == 422
    assert r.json()["error"]["message"] == "Укажите купленные позиции или сумму"


async def test_framework_errors_are_in_russian(client):
    r = await client.get("/no-such-page")
    assert r.status_code == 404
    assert r.json()["error"]["message"] == "Не найдено"
    r = await client.get("/circles", headers={"Authorization": "Bearer nonsense"})
    assert r.status_code == 401
    assert r.json()["error"]["message"] == "Войдите снова"


def test_messages_for_every_kind_of_check():
    assert validation_message({"type": "missing", "loc": ("body", "title")}) == "Название: обязательное поле"
    assert (
        validation_message({"type": "string_too_long", "loc": ("body", "note"), "ctx": {"max_length": 500}})
        == "Заметка: слишком длинно: не больше 500 симв."
    )
    assert (
        validation_message({"type": "literal_error", "loc": ("body", "rest"), "ctx": {"expected": "'close' or 'keep'"}})
        == "Допустимо: 'close' или 'keep'"
    )
    assert validation_message({"type": "something_new", "loc": ("body", "x")}) == "Неверное значение"
