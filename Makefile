.PHONY: up down logs ps migrate test lint format make-admin

up:            ## build and start db, api, worker, nginx
	docker compose up -d --build

down:
	docker compose down

logs:
	docker compose logs -f api worker

ps:
	docker compose ps

migrate:       ## apply SQL migrations (also done automatically when api starts)
	docker compose run --rm api true

test:          ## run the integration tests against the test database
	docker compose --profile test run --rm --build tests

lint:
	cd backend && ruff check . && ruff format --check .

format:
	cd backend && ruff check --fix . && ruff format .

make-admin:    ## make PHONE=+992901234567 make-admin
	docker compose exec api python -m app.cli make-admin $(PHONE)
