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

## Быстрый старт (Docker)

```bash
cp .env.example .env        # задайте пароли и JWT_SECRET
make up                     # db + api + worker + nginx, миграции применяются автоматически
open http://localhost/api/docs   # Swagger (кроме APP_ENV=prod)
open http://localhost/admin/     # админ-панель (вход — администратор платформы)
```

SMS-коды в режиме разработки пишутся в лог: `make logs`.

Первый администратор платформы — зарегистрируйтесь через API/приложение, затем:

```bash
make make-admin PHONE=+992901234567
```

## Тесты

```bash
make test     # интеграционные тесты против отдельной БД family_shopping_test
make lint
```

Тестовая база создаётся скриптом `deploy/mysql/init` при **первом** запуске пустого тома MySQL.
Если том уже был, создайте её вручную или выполните `docker compose down -v` (удалит данные).

## Устройство

Подробно — в [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): модули, права, жизненный цикл заявки,
пуш-уведомления и решения, принятые относительно исходного ТЗ.
