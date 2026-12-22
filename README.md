# Харид — семейный трекер покупок, услуг и расходов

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

## Raspberry Pi 3 (сервер)

Pi 3 B (1 ГБ памяти) тянет весь стек, но собирать образы на нём долго и не хватает памяти,
поэтому GitHub Actions собирает готовые образы для arm64 (`.github/workflows/images.yml`),
а Pi их только скачивает. `docker-compose.pi.yml` урезает MySQL до ~150 МБ и бережёт SD-карту.

1. Запишите на карту **Raspberry Pi OS Lite (64-bit)** через Raspberry Pi Imager
   (сразу включите SSH, задайте пользователя и Wi-Fi). MySQL 8 для 32-битной системы нет:
   `uname -m` должен показать `aarch64`.
2. Swap 1 ГБ (на всякий случай при пиках):
   ```
   sudo sed -i 's/^CONF_SWAPSIZE=.*/CONF_SWAPSIZE=1024/' /etc/dphys-swapfile
   sudo systemctl restart dphys-swapfile
   ```
3. Docker:
   ```
   curl -fsSL https://get.docker.com | sh
   sudo usermod -aG docker $USER   # потом перелогиньтесь
   sudo apt install -y git make
   ```
4. Доступ к образам (репозиторий приватный, поэтому и образы тоже):
   GitHub → Settings → Developer settings → Personal access tokens (classic) → токен с правом
   `read:packages`, затем `docker login ghcr.io -u <логин>` и вставьте токен как пароль.
5. Проект:
   ```
   git clone https://github.com/A-Shermatov/family_shopping.git && cd family_shopping
   make pi-setup        # создаст .env и включит режим Raspberry Pi
   nano .env            # NGROK_AUTHTOKEN, NGROK_DOMAIN, PUBLIC_APP_URL
   make ngrok           # первый запуск 5–10 минут: скачивание и создание базы
   make create-admin PHONE=+992... NAME="Админ"
   ```
6. Обновление после новых коммитов: `make update` (подождите, пока на GitHub пройдёт «Images»).

После перезагрузки Pi всё (включая туннель) поднимается само. Резервная копия базы: `make backup`
(SD-карты изнашиваются — копируйте `backups/` на другой диск; ещё надёжнее держать Docker на USB-SSD).

## Доступ с телефона через ngrok

Даёт постоянный адрес `https://<домен>.ngrok-free.app` без белого IP и сертификатов;
Живые обновления (SSE) работают через него же.

1. Зарегистрируйтесь на dashboard.ngrok.com, скопируйте **Your Authtoken**,
   в разделе **Domains** создайте бесплатный статический домен.
2. В `.env`:
   ```
   NGROK_AUTHTOKEN=...
   NGROK_DOMAIN=quiet-otter-123.ngrok-free.app
   PUBLIC_APP_URL=https://quiet-otter-123.ngrok-free.app
   ```
3. `make ngrok` — поднимет стек и туннель и проверит `/api/health` снаружи.
4. В приложении: Настройки → Сервер → `quiet-otter-123.ngrok-free.app`.

Остановить туннель: `make ngrok-down`. Запросы видно в инспекторе: http://127.0.0.1:4040.

## Живые обновления

Приложение держит поток Server-Sent Events `GET /api/v1/events` (обычный HTTP, только от сервера к телефону). Любое изменение в круге (список, расходы,
участники, категории, настройки — из приложения, админки или воркера) триггером
пишется в `circle_changes`; API сразу после записи (а для воркера — в течение секунды)
отправляет телефонам `{"type":"changed","circle_ids":[…]}`, и они перезагружают
только этот круг.

## Устройство

Подробно — в [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): модули, права, жизненный цикл заявки,
пуш-уведомления и решения, принятые относительно исходного ТЗ.
