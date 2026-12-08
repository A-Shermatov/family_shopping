from app.modules.auth.sms import console_sender
from tests.conftest import new_phone, register


async def test_register_login_and_me(client):
    user = await register(client, "Алишер")
    r = await user.get("/me")
    assert r.status_code == 200
    body = r.json()
    assert body["name"] == "Алишер"
    assert body["phone"] == user.phone
    assert body["email"] is None

    r = await client.post("/auth/login", json={"phone": user.phone, "password": user.password})
    assert r.status_code == 200
    assert r.json()["user_id"] == user.id


async def test_local_number_format_is_normalised(client):
    user = await register(client, "Локальный")
    local = user.phone.removeprefix("+992")  # 93xxxxxxx without country code
    r = await client.post("/auth/login", json={"phone": local, "password": user.password})
    assert r.status_code == 200, r.text


async def test_phone_is_unique(client):
    user = await register(client)
    r = await client.post("/auth/request-code", json={"phone": user.phone, "purpose": "register"})
    assert r.status_code == 409
    assert r.json()["error"]["code"] == "phone_taken"


async def test_optional_email_can_be_added_and_is_unique(client):
    a = await register(client)
    b = await register(client)
    r = await a.patch("/me", json={"email": "Family@Example.com"})
    assert r.status_code == 200
    assert r.json()["email"] == "family@example.com"
    r = await b.patch("/me", json={"email": "family@example.com"})
    assert r.status_code == 409
    r = await a.patch("/me", json={"email": ""})
    assert r.json()["email"] is None


async def test_wrong_code_is_counted_and_blocks_after_limit(client):
    phone = new_phone()
    await client.post("/auth/request-code", json={"phone": phone, "purpose": "register"})
    real = console_sender().sent[phone]
    wrong = "000000" if real != "000000" else "111111"
    payload = {"phone": phone, "code": wrong, "name": "X", "password": "secret-pass-123"}
    for _ in range(5):
        r = await client.post("/auth/register", json=payload)
        assert r.json()["error"]["code"] == "code_invalid"
    r = await client.post("/auth/register", json={**payload, "code": real})
    assert r.status_code == 400
    assert r.json()["error"]["code"] == "code_attempts_exceeded"


async def test_bad_password(client):
    user = await register(client)
    r = await client.post("/auth/login", json={"phone": user.phone, "password": "wrong-password"})
    assert r.status_code == 401
    assert r.json()["error"]["code"] == "invalid_credentials"


async def test_refresh_rotation_and_reuse_detection(client):
    user = await register(client)
    old_refresh = user.tokens["refresh_token"]
    r = await client.post("/auth/refresh", json={"refresh_token": old_refresh})
    assert r.status_code == 200
    new_tokens = r.json()
    assert new_tokens["refresh_token"] != old_refresh

    # Immediately reusing the old token is treated as a harmless race.
    r = await client.post("/auth/refresh", json={"refresh_token": old_refresh})
    assert r.json()["error"]["code"] == "refresh_token_rotated"

    r = await client.post("/auth/refresh", json={"refresh_token": new_tokens["refresh_token"]})
    assert r.status_code == 200


async def test_logout_all_revokes_access_token_immediately(client):
    user = await register(client)
    r = await user.post("/auth/logout-all")
    assert r.status_code == 200
    r = await user.get("/me")
    assert r.status_code == 401
    assert r.json()["error"]["code"] == "session_revoked"
    r = await client.post("/auth/refresh", json={"refresh_token": user.tokens["refresh_token"]})
    assert r.status_code == 401


async def test_reset_password_by_sms(client):
    user = await register(client)
    r = await client.post("/auth/request-code", json={"phone": user.phone, "purpose": "reset_password"})
    assert r.status_code == 202
    code = console_sender().sent[user.phone]
    r = await client.post(
        "/auth/reset-password", json={"phone": user.phone, "code": code, "new_password": "brand-new-pass"}
    )
    assert r.status_code == 200
    r = await client.post("/auth/login", json={"phone": user.phone, "password": "brand-new-pass"})
    assert r.status_code == 200


async def test_reset_for_unknown_phone_looks_the_same(client):
    r = await client.post("/auth/request-code", json={"phone": new_phone(), "purpose": "reset_password"})
    assert r.status_code == 202


async def test_config_reports_verification(client):
    r = await client.get("/auth/config")
    assert r.json() == {"phone_verification": True, "sms_available": True}


async def test_registration_without_sms_when_verification_is_off(client, monkeypatch):
    from app.core.config import get_settings

    settings = get_settings()
    monkeypatch.setattr(settings, "phone_verification", False)
    monkeypatch.setattr(settings, "sms_provider", "disabled")

    r = await client.get("/auth/config")
    assert r.json() == {"phone_verification": False, "sms_available": False}

    phone = new_phone()
    r = await client.post("/auth/register", json={"phone": phone, "name": "Без SMS", "password": "secret-pass-123"})
    assert r.status_code == 201, r.text
    r = await client.post("/auth/register", json={"phone": phone, "name": "Дубль", "password": "secret-pass-123"})
    assert r.status_code == 409

    r = await client.post("/auth/request-code", json={"phone": phone, "purpose": "reset_password"})
    assert r.status_code == 400
    assert r.json()["error"]["code"] == "sms_unavailable"


async def test_code_required_when_verification_is_on(client):
    r = await client.post("/auth/register", json={"phone": new_phone(), "name": "X", "password": "secret-pass-123"})
    assert r.status_code == 400
    assert r.json()["error"]["code"] == "code_required"
