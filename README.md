# Семейный трекер покупок, услуг и расходов

Совместный список покупок для семьи или любой группы («круга»): любой участник добавляет заявку,
кто идёт в магазин — берёт позиции в работу, по итогу оформляет расход, а некупленное само
возвращается в общий список.

| Часть | Статус | Технологии |
|---|---|---|
| `backend/` — API | ✅ этап 1 | Python 3.12, FastAPI, модульный монолит, чистый SQL (aiomysql), MySQL 8, dbmate |
| `mobile/` — приложение | ✅ этап 2 (см. mobile/README.md) | Flutter (iOS/Android), Riverpod, Dio, FCM |
| `admin/` — веб-админка | ✅ этап 3 | Angular 22, TypeScript, сигналы, zoneless |

Макет интерфейса: https://claude.ai/artifact/KLmtNRDFjqJUFvMjPZK8kR

## Запуск (всё в Docker)

Нужны только Docker и `make`.

```bash
make up                                            # создаст .env с паролями, соберёт и поднимет всё
make create-admin PHONE=+992901234567 NAME="Имя"   # первый администратор (спросит пароль)
```

- API и Swagger: http://localhost/api/docs (кроме `APP_ENV=prod`)
- Админ-панель: http://localhost/admin/
- Мобильное приложение подключается к `http://<адрес сервера>/api/v1`

| Команда | Что делает |
|---|---|
| `make up` / `make down` | поднять / остановить: db, api, worker, admin-web, nginx |
| `make logs` | логи api, воркера, админки и nginx |
| `make test` | интеграционные тесты в Docker на отдельной базе |
| `make lint` | ruff в Docker |
| `make backup` | дамп базы в `./backups/` |

**SMS пока не подключены** (`PHONE_VERIFICATION=false`, `SMS_PROVIDER=disabled`): регистрация по номеру
без кода, а забытый пароль восстанавливает администратор — «Выдать временный пароль» в карточке пользователя.
Когда появится SMS-шлюз, достаточно включить `PHONE_VERIFICATION=true` и подключить провайдера.

**Порт.** nginx слушает порт из `HTTP_PORT` в `.env` (по умолчанию 80). Если 80 уже занят
(`failed to bind host port 0.0.0.0:80`), поставьте, например, `HTTP_PORT=8080` и снова `make up`.

**HTTPS** на сервере настраивается перед nginx.

Тестовая база создаётся при **первом** запуске пустого тома MySQL. Если том уже был — `docker compose down -v`
(удалит данные) или создайте базу `family_shopping_test` вручную.

## Устройство

Подробно — в [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): модули, права, жизненный цикл заявки,
пуш-уведомления и решения, принятые относительно исходного ТЗ.
