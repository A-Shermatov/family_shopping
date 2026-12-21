# Port nginx listens on, read from .env (HTTP_PORT), 80 by default.
PORT := $(or $(shell grep -E '^HTTP_PORT=' .env 2>/dev/null | cut -d= -f2 | tr -d '[:space:]'),80)
URL := http://localhost$(if $(filter 80,$(PORT)),,:$(PORT))

# On the Raspberry Pi (.env has COMPOSE_FILE=...docker-compose.pi.yml) images are pulled, not built.
PI := $(shell grep -qE '^COMPOSE_FILE=.*docker-compose\.pi\.yml' .env 2>/dev/null && echo 1)
UP_FLAGS := $(if $(PI),--pull always --no-build,--build)

.PHONY: pi-setup update init up down restart logs ps create-admin make-admin test lint format backup ngrok ngrok-down

init:          ## create .env with generated secrets (once)
	sh scripts/init-env.sh

up: init       ## build and start everything: db, api, worker, admin-web, nginx
	docker compose up -d $(UP_FLAGS)
	@# nginx reads its config (and, before resolve, the containers' addresses) only at start
	docker compose restart nginx
	docker compose up -d --no-build --wait
	@echo "API:     $(URL)/api/docs"
	@echo "Админка: $(URL)/admin/"

down:
	docker compose --profile ngrok down

NGROK_DOMAIN := $(shell grep -E '^NGROK_DOMAIN=' .env 2>/dev/null | cut -d= -f2 | tr -d '[:space:]')
NGROK_TOKEN := $(shell grep -E '^NGROK_AUTHTOKEN=' .env 2>/dev/null | cut -d= -f2 | tr -d '[:space:]')

ngrok: up      ## public https://<NGROK_DOMAIN> for the phone (API + WebSocket + admin)
	@test -n "$(NGROK_TOKEN)" || { echo "Впишите NGROK_AUTHTOKEN в .env (dashboard.ngrok.com → Your Authtoken)"; exit 1; }
	@test -n "$(NGROK_DOMAIN)" || { echo "Впишите NGROK_DOMAIN в .env (dashboard.ngrok.com → Domains)"; exit 1; }
	@grep -q "^PUBLIC_APP_URL=https://$(NGROK_DOMAIN)$$" .env || \
		echo "Совет: PUBLIC_APP_URL=https://$(NGROK_DOMAIN) в .env — тогда ссылки-приглашения будут рабочими (потом make up)"
	docker compose --profile ngrok up -d --no-deps ngrok
	@echo "Жду, пока туннель поднимется..."
	@for i in $$(seq 1 12); do \
		curl -fsS -o /dev/null -H 'ngrok-skip-browser-warning: 1' https://$(NGROK_DOMAIN)/api/health && { echo "ngrok работает"; exit 0; }; \
		sleep 5; \
	done; \
	echo "Туннель не отвечает. Последние строки ngrok:"; docker compose logs --tail=20 ngrok; exit 1
	@echo "Сервер для приложения: https://$(NGROK_DOMAIN)"
	@echo "Админка:               https://$(NGROK_DOMAIN)/admin/"
	@echo "Инспектор запросов:    http://127.0.0.1:4040"

pi-setup: init  ## Raspberry Pi: use ready-made arm64 images and low-memory MySQL (once)
	@test "$$(uname -m)" = aarch64 || { echo "Нужна 64-битная система (uname -m = aarch64), сейчас: $$(uname -m). Поставьте Raspberry Pi OS Lite (64-bit)."; exit 1; }
	@grep -q '^COMPOSE_FILE=' .env || echo 'COMPOSE_FILE=docker-compose.yml:docker-compose.pi.yml' >> .env
	@echo "Готово: на этой машине образы будут скачиваться из ghcr.io, а не собираться."
	@awk '/SwapTotal/ { if ($$2 < 900000) print "Совет: swap меньше 1 ГБ — увеличьте (README, раздел Raspberry Pi)." }' /proc/meminfo
	@docker pull -q ghcr.io/a-shermatov/family-shopping-api:latest >/dev/null 2>&1 || \
		echo "Нет доступа к ghcr.io: выполните docker login ghcr.io -u <ваш GitHub-логин> (токен с правом read:packages)"

update:        ## git pull + fresh images/containers (migrations run on api start)
	git pull --ff-only
	$(MAKE) up
	docker image prune -f

ngrok-down:
	docker compose stop ngrok

restart:
	docker compose restart api worker admin-web nginx

logs:
	docker compose logs -f --tail=100 api worker admin-web nginx

ps:
	docker compose ps

create-admin:  ## make create-admin PHONE=+992901234567 NAME="Имя"  (спросит пароль)
	docker compose exec api python -m app.cli create-admin $(PHONE) "$(NAME)"

make-admin:    ## make make-admin PHONE=+992901234567  (уже зарегистрированный пользователь)
	docker compose exec api python -m app.cli make-admin $(PHONE)

test:          ## integration tests in Docker against the family_shopping_test database
	docker compose --profile test run --rm --build tests

lint:          ## ruff in Docker, nothing to install locally
	docker compose --profile test run --rm --build --no-deps --entrypoint "" tests sh -c "ruff check . && ruff format --check ."

backup:        ## dump the database to ./backups/
	mkdir -p backups
	docker compose exec -T db sh -c 'mysqldump -uroot -p"$$MYSQL_ROOT_PASSWORD" --single-transaction --routines --triggers "$$MYSQL_DATABASE"' > backups/family_shopping_$$(date +%Y%m%d_%H%M%S).sql
	@echo "Готово: backups/"
