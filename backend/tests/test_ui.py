"""Backend-driven UI, stage 1: the app's theme set from the admin panel."""

from tests.conftest import make_platform_admin

THEME = {
    "font": "inter",
    "radius": {"card": 12, "field": 10, "button": 12, "sheet": 24},
    "colors": {"light": {"acc": "#1F5FBF", "hero": "#1F5FBF"}, "dark": {"acc": "#8FB8FF"}},
}


async def _admin(make_user):
    admin = await make_user("Админ")
    await make_platform_admin(admin)
    return admin


async def test_bundle_without_versions_is_defaults_and_open_without_sign_in(client):
    r = await client.get("/ui/bundle")
    assert r.status_code == 200
    data = r.json()
    assert data["revision"] == 0
    assert data["schema"] == 1
    assert data["theme"]["font"] == "manrope"
    assert data["theme"]["colors"] == {"light": {}, "dark": {}}
    assert data["theme"]["radius"] == {"card": 20, "field": 14, "button": 18, "sheet": 30}
    assert r.headers["etag"]


async def test_etag_gives_304(client):
    r = await client.get("/ui/bundle")
    etag = r.headers["etag"]
    r = await client.get("/ui/bundle", headers={"If-None-Match": etag})
    assert r.status_code == 304
    assert r.content == b""
    # A weak ETag from nginx's gzip matches too.
    r = await client.get("/ui/bundle", headers={"If-None-Match": f"W/{etag}"})
    assert r.status_code == 304
    r = await client.get("/ui/bundle", headers={"If-None-Match": '"something-else"'})
    assert r.status_code == 200


async def test_regular_user_cannot_edit(make_user):
    user = await make_user()
    r = await user.post("/platform-admin/ui/versions", json={"body": {"theme": THEME}})
    assert r.status_code == 403
    r = await user.get("/platform-admin/ui/meta")
    assert r.status_code == 403


async def test_draft_is_not_served_until_published(make_user, client):
    admin = await _admin(make_user)
    r = await admin.post("/platform-admin/ui/versions", json={"body": {"theme": THEME}, "note": "синяя тема"})
    assert r.status_code == 201, r.text
    draft = r.json()
    assert draft["status"] == "draft"
    assert draft["revision"] is None
    assert draft["note"] == "синяя тема"

    before = (await client.get("/ui/bundle")).json()
    assert before["revision"] == 0

    r = await admin.post(f"/platform-admin/ui/versions/{draft['id']}/publish")
    assert r.status_code == 200, r.text
    assert r.json()["status"] == "published"
    assert r.json()["revision"] == 1

    after = (await client.get("/ui/bundle")).json()
    assert after["revision"] == 1
    assert after["theme"]["font"] == "inter"
    assert after["theme"]["colors"]["light"] == {"acc": "#1F5FBF", "hero": "#1F5FBF"}
    assert after["theme"]["radius"]["sheet"] == 24

    r = await admin.get("/platform-admin/audit")
    actions = [e["action"] for e in r.json()["items"]]
    assert actions[:2] == ["ui.publish", "ui.draft_create"]


async def test_published_version_cannot_be_edited_or_deleted(make_user):
    admin = await _admin(make_user)
    version_id = (await admin.post("/platform-admin/ui/versions", json={"body": {}})).json()["id"]
    await admin.post(f"/platform-admin/ui/versions/{version_id}/publish")
    r = await admin.put(f"/platform-admin/ui/versions/{version_id}", json={"body": {"theme": THEME}})
    assert r.status_code == 409
    assert r.json()["error"]["code"] == "ui_version_not_draft"
    r = await admin.delete(f"/platform-admin/ui/versions/{version_id}")
    assert r.status_code == 409
    r = await admin.post(f"/platform-admin/ui/versions/{version_id}/publish")
    assert r.status_code == 409


async def test_draft_edit_and_delete(make_user):
    admin = await _admin(make_user)
    version_id = (await admin.post("/platform-admin/ui/versions", json={"body": {}})).json()["id"]
    r = await admin.put(f"/platform-admin/ui/versions/{version_id}", json={"body": {"theme": THEME}, "note": "v2"})
    assert r.status_code == 200, r.text
    assert r.json()["body"]["theme"]["font"] == "inter"
    r = await admin.delete(f"/platform-admin/ui/versions/{version_id}")
    assert r.status_code == 200
    r = await admin.get(f"/platform-admin/ui/versions/{version_id}")
    assert r.status_code == 404


async def test_bad_values_are_refused(make_user):
    admin = await _admin(make_user)
    bad = [
        {"theme": {"colors": {"light": {"acc": "green"}}}},
        {"theme": {"colors": {"light": {"notAToken": "#FFFFFF"}}}},
        {"theme": {"font": "comic_sans"}},
        {"theme": {"radius": {"card": 100}}},
        {"theme": {}, "screens": {}},
    ]
    for body in bad:
        r = await admin.post("/platform-admin/ui/versions", json={"body": body})
        assert r.status_code == 422, body
    r = await admin.post(
        "/platform-admin/ui/versions", json={"body": {"theme": {"colors": {"dark": {"scrim": "#00000099"}}}}}
    )
    assert r.status_code == 201, r.text


async def test_rollback_publishes_a_copy_under_a_new_revision(make_user, client):
    admin = await _admin(make_user)
    first = (await admin.post("/platform-admin/ui/versions", json={"body": {"theme": {"font": "nunito"}}})).json()
    await admin.post(f"/platform-admin/ui/versions/{first['id']}/publish")
    second = (await admin.post("/platform-admin/ui/versions", json={"body": {"theme": THEME}})).json()
    await admin.post(f"/platform-admin/ui/versions/{second['id']}/publish")
    assert (await client.get("/ui/bundle")).json()["theme"]["font"] == "inter"

    r = await admin.post(f"/platform-admin/ui/versions/{first['id']}/publish")
    assert r.status_code == 200, r.text
    rolled = r.json()
    assert rolled["id"] != first["id"]
    assert rolled["revision"] == 3
    assert rolled["note"] == "Откат к версии 1"

    bundle = (await client.get("/ui/bundle")).json()
    assert bundle["revision"] == 3
    assert bundle["theme"]["font"] == "nunito"

    versions = (await admin.get("/platform-admin/ui/versions")).json()
    assert [v["status"] for v in versions] == ["published", "archived", "archived"]
    audit = (await admin.get("/platform-admin/audit")).json()["items"]
    assert audit[0]["action"] == "ui.rollback"


async def test_meta_lists_defaults_and_choices(make_user):
    admin = await _admin(make_user)
    r = await admin.get("/platform-admin/ui/meta")
    assert r.status_code == 200
    meta = r.json()
    assert "manrope" in meta["fonts"]
    assert len(meta["color_tokens"]) == 23
    assert meta["defaults"]["light"]["acc"] == "#0F8A5F"
    assert set(meta["defaults"]["dark"]) == set(meta["color_tokens"])
    assert meta["json_schema"]["title"] == "UiBody"
