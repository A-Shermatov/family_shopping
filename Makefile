# Port nginx listens on, read from .env (HTTP_PORT), 80 by default.
PORT := $(or $(shell grep -E '^HTTP_PORT=' .env 2>/dev/null | cut -d= -f2 | tr -d '[:space:]'),80)
URL := http://localhost$(if $(filter 80,$(PORT)),,:$(PORT))

.PHONY: init up down restart logs ps create-admin make-admin test lint format backup

init:          ## create .env with generated secrets (once)
	sh scripts/init-env.sh

up: init       ## build and start everything: db, api, worker, admin-web, nginx
	docker compose up -d --build --wait
	@echo "API:     $(URL)/api/docs"
	@echo "Админка: $(URL)/admin/"

down:
	docker compose down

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
