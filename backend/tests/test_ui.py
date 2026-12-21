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
    assert data["schema"] == 4
    assert "screens" not in data  # an app without X-UI-Schema gets the theme only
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
        {"theme": {}, "unknown": {}},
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


HOME = {
    "blocks": [
        {"id": "header", "type": "circle_header"},
        {
            "id": "ny",
            "type": "banner",
            "props": {"title": "С Новым годом!", "text": "Подведите итоги года", "tone": "carry", "icon": "gift"},
            "action": {"type": "navigate", "route": "/reports"},
            "show": {"from": "2026-12-25", "to": "2027-01-10"},
        },
        {"id": "month", "type": "month_spending", "props": {"show_budget": False}},
        {"id": "feed", "type": "feed", "props": {"limit": 10}},
    ],
    "fab": [{"label": "Расход", "icon": "add", "action": {"type": "sheet", "name": "quick_expense"}}],
}


async def test_screens_go_only_to_apps_that_understand_them(make_user, client):
    admin = await _admin(make_user)
    r = await admin.post(
        "/platform-admin/ui/versions", json={"body": {"theme": THEME, "screens": {"personal_home": HOME}}}
    )
    assert r.status_code == 201, r.text
    await admin.post(f"/platform-admin/ui/versions/{r.json()['id']}/publish")

    old = (await client.get("/ui/bundle")).json()
    assert "screens" not in old
    assert old["theme"]["font"] == "inter"

    r = await client.get("/ui/bundle", headers={"X-UI-Schema": "2"})
    new = r.json()
    screen = new["screens"]["personal_home"]
    assert [b["type"] for b in screen["blocks"]] == ["circle_header", "banner", "month_spending", "feed"]
    banner = screen["blocks"][1]
    assert banner["show"] == {"from": "2026-12-25", "to": "2027-01-10"}
    assert banner["action"] == {"type": "navigate", "route": "/reports"}
    assert banner["props"]["dismissible"] is True  # default filled in
    assert screen["blocks"][2]["props"] == {"show_budget": False, "show_chips": True}
    assert screen["fab"][0]["style"] == "primary"
    # Old and new apps have different bodies, so different ETags.
    assert r.headers["etag"] != (await client.get("/ui/bundle")).headers["etag"]


async def test_bad_screens_are_refused(make_user):
    admin = await _admin(make_user)

    def with_blocks(*blocks, fab=()):
        return {"body": {"screens": {"personal_home": {"blocks": list(blocks), "fab": list(fab)}}}}

    bad = [
        with_blocks({"id": "a", "type": "carousel"}),
        with_blocks({"id": "a", "type": "feed"}, {"id": "a", "type": "text", "props": {"text": "x"}}),
        with_blocks({"id": "Bad Id", "type": "feed"}),
        with_blocks(
            {"id": "b", "type": "banner", "props": {"title": "x"}, "action": {"type": "navigate", "route": "/admin"}}
        ),
        with_blocks(
            {"id": "b", "type": "banner", "props": {"title": "x"}, "action": {"type": "open_url", "url": "https://x"}}
        ),
        with_blocks({"id": "b", "type": "banner", "props": {"title": ""}}),
        with_blocks({"id": "f", "type": "feed", "props": {"limit": 500}}),
        with_blocks({"id": "f", "type": "feed", "show": {"from": "2027-01-10", "to": "2026-12-25"}}),
        with_blocks(fab=[{"label": "x", "action": {"type": "sheet", "name": "delete_everything"}}]),
        {"body": {"screens": {"settings": {"blocks": []}}}},
    ]
    for body in bad:
        r = await admin.post("/platform-admin/ui/versions", json=body)
        assert r.status_code == 422, body


async def test_preview_bundle_shows_the_newest_draft_to_admins_only(make_user, client):
    admin = await _admin(make_user)
    user = await make_user()
    published = (await admin.post("/platform-admin/ui/versions", json={"body": {"theme": {"font": "nunito"}}})).json()
    await admin.post(f"/platform-admin/ui/versions/{published['id']}/publish")
    await admin.post("/platform-admin/ui/versions", json={"body": {"screens": {"personal_home": HOME}}})

    r = await user.get("/platform-admin/ui/preview-bundle")
    assert r.status_code == 403

    preview = (await admin.get("/platform-admin/ui/preview-bundle")).json()
    assert preview["preview"] is True
    assert preview["theme"]["font"] == "manrope"  # the draft's theme, not the published one
    assert preview["screens"]["personal_home"]["blocks"][0]["id"] == "header"

    public = (await client.get("/ui/bundle", headers={"X-UI-Schema": "2"})).json()
    assert public["theme"]["font"] == "nunito"
    assert public["screens"] == {}


async def test_preview_after_a_publication_shows_it_not_an_older_draft(make_user):
    admin = await _admin(make_user)
    leftover = (await admin.post("/platform-admin/ui/versions", json={"body": {"theme": {"font": "nunito"}}})).json()
    work = (await admin.post("/platform-admin/ui/versions", json={"body": {"theme": {"font": "rubik"}}})).json()
    preview = (await admin.get("/platform-admin/ui/preview-bundle")).json()
    assert preview["theme"]["font"] == "rubik"
    assert preview["draft"] is True

    await admin.post(f"/platform-admin/ui/versions/{work['id']}/publish")
    # The old draft is still there, but the phone must show what was just published.
    preview = (await admin.get("/platform-admin/ui/preview-bundle")).json()
    assert preview["theme"]["font"] == "rubik"
    assert preview["revision"] == 1
    assert preview["draft"] is False

    # Work goes on in the old draft again: now it is the newest thing to preview.
    await admin.put(f"/platform-admin/ui/versions/{leftover['id']}", json={"body": {"theme": {"font": "inter"}}})
    preview = (await admin.get("/platform-admin/ui/preview-bundle")).json()
    assert preview["theme"]["font"] == "inter"
    assert preview["draft"] is True


async def test_a_slow_request_does_not_cache_the_old_bundle_after_a_publication(monkeypatch):
    from app.modules.ui import repository, service

    real_published = repository.published

    async def published_then_publication(conn):
        row = await real_published(conn)
        service.forget_cache()  # a publication lands while this request is still busy
        return row

    monkeypatch.setattr(repository, "published", published_then_publication)
    await service.bundle(3)
    # What it read is already old: the next request must ask the database again.
    assert 3 not in service._cache
    monkeypatch.setattr(repository, "published", real_published)
    await service.bundle(3)
    assert 3 in service._cache


async def test_gradients_for_the_hero_card_and_banners(make_user, client):
    admin = await _admin(make_user)
    gradient = {"from": "#0F8A5F", "to": "#2B6CB0", "angle": 90}
    banner = {
        "id": "promo",
        "type": "banner",
        "props": {"title": "Скидки", "gradient": {"from": "#FF7A59", "to": "#FFC15E"}},
    }
    body = {
        "theme": {"gradients": {"light": {"hero": gradient}}},
        "screens": {"personal_home": {"blocks": [banner]}},
    }
    r = await admin.post("/platform-admin/ui/versions", json={"body": body})
    assert r.status_code == 201, r.text
    await admin.post(f"/platform-admin/ui/versions/{r.json()['id']}/publish")

    bundle = (await client.get("/ui/bundle", headers={"X-UI-Schema": "3"})).json()
    assert bundle["theme"]["gradients"]["light"]["hero"] == gradient
    assert bundle["screens"]["personal_home"]["blocks"][0]["props"]["gradient"] == {
        "from": "#FF7A59",
        "to": "#FFC15E",
        "angle": 135,
    }

    bad = [
        {"theme": {"gradients": {"light": {"hero": {**gradient, "angle": 360}}}}},
        {"theme": {"gradients": {"light": {"card": gradient}}}},  # only the hero card for now
        {"theme": {"gradients": {"dark": {"hero": {"from": "red", "to": "#000000"}}}}},
    ]
    for b in bad:
        r = await admin.post("/platform-admin/ui/versions", json={"body": b})
        assert r.status_code == 422, b
    meta = (await admin.get("/platform-admin/ui/meta")).json()
    assert meta["gradient_tokens"] == ["hero"]


async def test_meta_gives_the_editor_its_choices(make_user):
    admin = await _admin(make_user)
    meta = (await admin.get("/platform-admin/ui/meta")).json()
    assert "banner" in meta["block_types"]
    assert "/reports" in meta["routes"]
    assert meta["sheets"] == ["income", "quick_expense"]
    assert meta["screen_defaults"]["personal_home"]["blocks"][0]["type"] == "circle_header"


async def test_built_in_screen_round_trips_through_a_draft(make_user):
    admin = await _admin(make_user)
    meta = (await admin.get("/platform-admin/ui/meta")).json()
    screen = meta["screen_defaults"]["personal_home"]
    r = await admin.post("/platform-admin/ui/versions", json={"body": {"screens": {"personal_home": screen}}})
    assert r.status_code == 201, r.text
    saved = r.json()["body"]["screens"]["personal_home"]
    # What the server sends back is accepted again unchanged (the admin panel re-saves it).
    r = await admin.put(
        f"/platform-admin/ui/versions/{r.json()['id']}", json={"body": {"screens": {"personal_home": saved}}}
    )
    assert r.status_code == 200, r.text
    assert [b["id"] for b in r.json()["body"]["screens"]["personal_home"]["blocks"]] == [
        "header",
        "month",
        "balance",
        "quick",
        "feed",
    ]


async def test_open_apps_hear_about_a_new_design_at_once(make_user):
    from app.modules.realtime.hub import Connection, hub
    from tests.test_realtime import FakeSocket

    admin = await _admin(make_user)
    user = await make_user()
    admin_conn = Connection(FakeSocket(), admin.id, set(), is_admin=True)
    user_conn = Connection(FakeSocket(), user.id, set())
    hub.add(admin_conn)
    hub.add(user_conn)
    try:

        def ui_messages(conn):
            return [m for m in conn.ws.sent if m.get("type") == "ui"]

        r = await admin.post("/platform-admin/ui/versions", json={"body": {"theme": THEME}})
        version_id = r.json()["id"]
        # A saved draft: only admins (who may preview it) are told.
        assert ui_messages(admin_conn) == [{"type": "ui", "draft": True}]
        assert ui_messages(user_conn) == []

        await admin.put(f"/platform-admin/ui/versions/{version_id}", json={"body": {"theme": {"font": "rubik"}}})
        assert len(ui_messages(admin_conn)) == 2

        r = await admin.post(f"/platform-admin/ui/versions/{version_id}/publish")
        assert r.json()["delivered"] == 2  # the admin panel says how many open apps were told
        assert ui_messages(user_conn) == [{"type": "ui", "revision": 1}]
        assert ui_messages(admin_conn)[-1] == {"type": "ui", "revision": 1}
    finally:
        hub.remove(admin_conn)
        hub.remove(user_conn)


STAGE4 = {
    "link_domains": ["jupiter.tj"],
    "nav": {
        "personal": [
            {"tab": "list", "label": "Главная", "icon": "home"},
            {"tab": "reports", "label": "Итоги", "icon": "chart"},
        ],
        "family": [
            {"tab": "list", "label": "Покупки", "icon": "list"},
            {"tab": "circle", "label": "Семья", "icon": "group"},
            {"tab": "reports", "label": "Отчёты"},
        ],
    },
    "screens": {
        "personal_home": {
            "blocks": [
                {"id": "header", "type": "circle_header"},
                {
                    "id": "site",
                    "type": "banner",
                    "props": {"title": "Наш сайт"},
                    "action": {"type": "open_url", "url": "https://www.jupiter.tj/news"},
                },
                {
                    "id": "welcome",
                    "type": "banner",
                    "props": {"title": "Добро пожаловать"},
                    "show": {"new_users_days": 7},
                },
                {"id": "feed", "type": "feed"},
            ],
            "fab": [{"label": "Расход", "action": {"type": "sheet", "name": "quick_expense"}}],
        },
        "shared_list_top": {
            "blocks": [
                {
                    "id": "owners",
                    "type": "banner",
                    "props": {"title": "Проверьте заявки на вступление"},
                    "action": {"type": "navigate", "route": "/circle"},
                    "show": {"roles": ["owner", "admin"]},
                }
            ]
        },
        "reports_top": {
            "blocks": [{"id": "tip", "type": "text", "props": {"text": "Совет: смотрите отчёт за неделю"}}]
        },
    },
}


async def test_stage4_bundle_and_older_apps(make_user, client):
    admin = await _admin(make_user)
    r = await admin.post("/platform-admin/ui/versions", json={"body": STAGE4})
    assert r.status_code == 201, r.text
    await admin.post(f"/platform-admin/ui/versions/{r.json()['id']}/publish")

    new = (await client.get("/ui/bundle", headers={"X-UI-Schema": "3"})).json()
    assert new["link_domains"] == ["jupiter.tj"]
    assert [t["tab"] for t in new["nav"]["family"]] == ["list", "circle", "reports"]
    assert set(new["screens"]) == {"personal_home", "shared_list_top", "reports_top"}
    assert new["screens"]["shared_list_top"]["blocks"][0]["show"]["roles"] == ["owner", "admin"]

    # A stage-2 app: no menu, no other screens, and no banner it would show to the wrong people
    # or whose link it couldn't open.
    old = (await client.get("/ui/bundle", headers={"X-UI-Schema": "2"})).json()
    assert "nav" not in old
    assert "link_domains" not in old
    assert list(old["screens"]) == ["personal_home"]
    assert [b["id"] for b in old["screens"]["personal_home"]["blocks"]] == ["header", "feed"]

    oldest = (await client.get("/ui/bundle")).json()
    assert "screens" not in oldest


async def test_stage4_bad_values_are_refused(make_user):
    admin = await _admin(make_user)

    def tabs(*keys):
        return [{"tab": k, "label": k} for k in keys]

    bad = [
        # a link to a domain that isn't allowed, or not https
        {
            "screens": {
                "reports_top": {
                    "blocks": [
                        {
                            "id": "x",
                            "type": "banner",
                            "props": {"title": "x"},
                            "action": {"type": "open_url", "url": "https://evil.example/"},
                        }
                    ]
                }
            }
        },
        {
            "link_domains": ["jupiter.tj"],
            "screens": {
                "reports_top": {
                    "blocks": [
                        {
                            "id": "x",
                            "type": "banner",
                            "props": {"title": "x"},
                            "action": {"type": "open_url", "url": "http://jupiter.tj/"},
                        }
                    ]
                }
            },
        },
        {
            "link_domains": ["jupiter.tj"],
            "screens": {
                "reports_top": {
                    "blocks": [
                        {
                            "id": "x",
                            "type": "banner",
                            "props": {"title": "x"},
                            "action": {"type": "open_url", "url": "https://notjupiter.tj/"},
                        }
                    ]
                }
            },
        },
        {"link_domains": ["not a domain"]},
        # only banners, text and spacers on the other screens, and no buttons there
        {"screens": {"shared_list_top": {"blocks": [{"id": "f", "type": "feed"}]}}},
        {
            "screens": {
                "reports_top": {"blocks": [], "fab": [{"label": "x", "action": {"type": "sheet", "name": "income"}}]}
            }
        },
        # menu: home tab required, no repeats, no «Мой список» in «Моё», 2–4 tabs
        {"nav": {"family": tabs("my", "reports")}},
        {"nav": {"family": tabs("list", "list")}},
        {"nav": {"personal": tabs("list", "my")}},
        {"nav": {"family": tabs("list")}},
        {"nav": {"family": [{"tab": "list", "label": "x" * 17}, {"tab": "my", "label": "y"}]}},
        {
            "screens": {
                "reports_top": {
                    "blocks": [
                        {
                            "id": "x",
                            "type": "banner",
                            "props": {"title": "x"},
                            "action": {"type": "sheet", "name": "income"},
                        }
                    ]
                }
            }
        },
        # show conditions
        {
            "screens": {
                "reports_top": {
                    "blocks": [{"id": "x", "type": "text", "props": {"text": "x"}, "show": {"roles": ["boss"]}}]
                }
            }
        },
        {
            "screens": {
                "reports_top": {
                    "blocks": [{"id": "x", "type": "text", "props": {"text": "x"}, "show": {"new_users_days": 0}}]
                }
            }
        },
    ]
    for body in bad:
        r = await admin.post("/platform-admin/ui/versions", json={"body": body})
        assert r.status_code == 422, body

    # A subdomain of an allowed domain is fine.
    ok = {
        "link_domains": ["jupiter.tj"],
        "screens": {
            "reports_top": {
                "blocks": [
                    {
                        "id": "x",
                        "type": "banner",
                        "props": {"title": "x"},
                        "action": {"type": "open_url", "url": "https://shop.jupiter.tj/a?b=1"},
                    }
                ]
            }
        },
    }
    r = await admin.post("/platform-admin/ui/versions", json={"body": ok})
    assert r.status_code == 201, r.text

    meta = (await admin.get("/platform-admin/ui/meta")).json()
    assert [t["tab"] for t in meta["nav_defaults"]["family"]] == ["list", "my", "reports", "circle"]


CONTENT = {
    "link_domains": ["jupiter.tj"],
    "texts": {
        "shared_list.empty_title": "Пусто, можно отдыхать",
        "my_list.empty_text": "Берите задачи из общего списка",
    },
    "notice": {"text": "Сервер на обслуживании до 18:00", "tone": "warn", "to": "2030-01-01T13:00:00Z"},
    "app_update": {"min_build": 3, "recommended_build": 5, "url": "https://apps.jupiter.tj/harid.apk"},
    "announcement": {
        "id": "new-design",
        "title": "Новый дизайн",
        "text": "Мы обновили приложение",
        "button": "Посмотреть отчёты",
        "action": {"type": "navigate", "route": "/reports"},
    },
    "quick_defaults": [
        {"title": "Обед", "amount": "25", "category": "Еда вне дома"},
        {"title": "Проезд", "amount": "3"},
    ],
}


async def test_texts_notice_update_and_announcement_reach_new_apps_only(make_user, client):
    admin = await _admin(make_user)
    r = await admin.post("/platform-admin/ui/versions", json={"body": CONTENT})
    assert r.status_code == 201, r.text
    await admin.post(f"/platform-admin/ui/versions/{r.json()['id']}/publish")

    new = (await client.get("/ui/bundle", headers={"X-UI-Schema": "4"})).json()
    assert new["schema"] == 4
    assert new["texts"]["shared_list.empty_title"] == "Пусто, можно отдыхать"
    assert new["notice"]["text"].startswith("Сервер")
    assert new["app_update"]["min_build"] == 3
    assert new["announcement"]["action"] == {"type": "navigate", "route": "/reports"}
    assert "quick_defaults" not in new  # the phone has no use for it

    old = (await client.get("/ui/bundle", headers={"X-UI-Schema": "3"})).json()
    for key in ("texts", "notice", "app_update", "announcement"):
        assert key not in old

    meta = (await admin.get("/platform-admin/ui/meta")).json()
    assert "shared_list.empty_title" in meta["text_keys"]
    assert "Еда вне дома" in meta["personal_categories"]


async def test_content_is_checked(make_user):
    admin = await _admin(make_user)
    bad = [
        {**CONTENT, "texts": {"nowhere.title": "x"}},
        {**CONTENT, "notice": {"text": "x", "from": "2030-01-02T00:00:00Z", "to": "2030-01-01T00:00:00Z"}},
        {**CONTENT, "app_update": {"min_build": 3, "url": "https://evil.example/x.apk"}},  # domain not allowed
        {**CONTENT, "app_update": {"url": "https://jupiter.tj/x.apk"}},  # no build at all
        {**CONTENT, "app_update": {"min_build": 5, "recommended_build": 3, "url": "https://jupiter.tj/x.apk"}},
        {**CONTENT, "announcement": {**CONTENT["announcement"], "action": {"type": "sheet", "name": "income"}}},
        {**CONTENT, "quick_defaults": [{"title": "x", "amount": "1", "category": "Нет такой"}]},
        {**CONTENT, "quick_defaults": [{"title": "x", "amount": "0"}]},
    ]
    for body in bad:
        r = await admin.post("/platform-admin/ui/versions", json={"body": body})
        assert r.status_code == 422, body


async def test_new_personal_space_starts_with_the_admin_quick_buttons(make_user):
    admin = await _admin(make_user)
    r = await admin.post("/platform-admin/ui/versions", json={"body": CONTENT})
    await admin.post(f"/platform-admin/ui/versions/{r.json()['id']}/publish")

    me = await make_user()
    personal = (await me.post("/circles/personal", json={})).json()
    buttons = (await me.get(f"/circles/{personal['id']}/quick-buttons")).json()
    assert [(b["title"], b["amount"]) for b in buttons] == [("Обед", "25.00"), ("Проезд", "3.00")]
    cats = {c["id"]: c["name"] for c in (await me.get(f"/circles/{personal['id']}/categories")).json()}
    assert cats[buttons[0]["category_id"]] == "Еда вне дома"
    assert buttons[1]["category_id"] is None


PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64


async def test_banner_picture_is_uploaded_once_and_served_to_anyone(make_user, client):
    admin = await _admin(make_user)
    user = await make_user()
    files = {"file": ("promo.png", PNG, "image/png")}
    assert (await user.post("/platform-admin/ui/images", files=files)).status_code == 403

    r = await admin.post("/platform-admin/ui/images", files=files)
    assert r.status_code == 201, r.text
    key = r.json()["key"]
    assert key.endswith(".png") and r.json()["url"] == f"/api/v1/ui/images/{key}"
    # The same file again: the same key, no second copy.
    assert (await admin.post("/platform-admin/ui/images", files=files)).json()["key"] == key

    img = await client.get(f"/ui/images/{key}")
    assert img.status_code == 200
    assert img.content == PNG
    assert img.headers["content-type"] == "image/png"
    assert "immutable" in img.headers["cache-control"]

    banner = {"id": "promo", "type": "banner", "props": {"title": "Скидки", "image": key}}
    r = await admin.post(
        "/platform-admin/ui/versions", json={"body": {"screens": {"shared_list_top": {"blocks": [banner]}}}}
    )
    assert r.status_code == 201, r.text

    bad = await admin.post("/platform-admin/ui/images", files={"file": ("x.txt", b"hello", "text/plain")})
    assert bad.status_code == 400
    big = await admin.post("/platform-admin/ui/images", files={"file": ("x.png", PNG + b"\x00" * 1024 * 1024)})
    assert big.status_code == 400
    assert (await client.get("/ui/images/" + "0" * 64 + ".png")).status_code == 404


async def test_banner_views_and_taps_add_up_for_the_admin(make_user, client):
    admin = await _admin(make_user)
    a, b = await make_user(), await make_user()
    view = {"screen": "shared_list_top", "block_id": "promo", "kind": "view"}
    tap = {**view, "kind": "tap"}
    assert (await client.post("/ui/events", json={"events": [view]})).status_code == 401
    assert (await a.post("/ui/events", json={"events": [view, tap]})).status_code == 200
    assert (await b.post("/ui/events", json={"events": [view]})).status_code == 200
    await b.post("/ui/events", json={"events": [{"screen": "announcement", "block_id": "a1", "kind": "view"}]})

    stats = (await admin.get("/platform-admin/ui/stats?days=7")).json()
    assert {"screen": "shared_list_top", "block_id": "promo", "views": 2, "taps": 1} in stats
    assert {"screen": "announcement", "block_id": "a1", "views": 1, "taps": 0} in stats
    assert (await a.get("/platform-admin/ui/stats")).status_code == 403
    bad = {"events": [{"screen": "x", "block_id": "<script>", "kind": "view"}]}
    assert (await a.post("/ui/events", json=bad)).status_code == 422
