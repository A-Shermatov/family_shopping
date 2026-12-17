# Port nginx listens on, read from .env (HTTP_PORT), 80 by default.
PORT := $(or $(shell grep -E '^HTTP_PORT=' .env 2>/dev/null | cut -d= -f2 | tr -d '[:space:]'),80)
URL := http://localhost$(if $(filter 80,$(PORT)),,:$(PORT))

.PHONY: init up down restart logs ps create-admin make-admin test lint format backup ngrok ngrok-down

init:          ## create .env with generated secrets (once)
	sh scripts/init-env.sh

up: init       ## build and start everything: db, api, worker, admin-web, nginx
	docker compose up -d --build --wait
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
	docker compose --profile ngrok up -d ngrok
	@sleep 3
	@curl -fsS -o /dev/null https://$(NGROK_DOMAIN)/api/health && echo "ngrok работает" || \
		{ echo "Туннель не отвечает, смотрите: docker compose logs ngrok"; exit 1; }
	@echo "Сервер для приложения: https://$(NGROK_DOMAIN)"
	@echo "Админка:               https://$(NGROK_DOMAIN)/admin/"
	@echo "Инспектор запросов:    http://127.0.0.1:4040"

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
