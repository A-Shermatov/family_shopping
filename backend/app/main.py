import logging
from collections.abc import AsyncIterator, Awaitable, Callable
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, Response
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import get_settings
from app.core.db import db, fetch_value
from app.core.errors import install_error_handlers
from app.modules.auth.router import router as auth_router
from app.modules.circles.router import router as circles_router
from app.modules.expenses.router import me_router as spending_router
from app.modules.expenses.router import router as expenses_router
from app.modules.incomes.router import router as incomes_router
from app.modules.items.router import router as items_router
from app.modules.notifications import service as _notifications  # noqa: F401  (registers event handlers)
from app.modules.notifications.router import router as devices_router
from app.modules.platform_admin.router import router as platform_admin_router
from app.modules.realtime.hub import hub
from app.modules.realtime.router import router as realtime_router
from app.modules.ui.router import router as ui_router
from app.modules.users.router import router as users_router

API_PREFIX = "/api/v1"


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncIterator[None]:
    settings = get_settings()
    logging.basicConfig(level=settings.log_level, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    await db.connect(settings)
    hub.start()
    try:
        yield
    finally:
        await hub.stop()
        await db.disconnect()


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title=settings.app_name,
        version="0.1.0",
        lifespan=lifespan,
        docs_url=None if settings.app_env == "prod" else "/api/docs",
        openapi_url=None if settings.app_env == "prod" else "/api/openapi.json",
    )
    if settings.cors_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origins,
            allow_credentials=False,
            allow_methods=["*"],
            allow_headers=["*"],
        )
    install_error_handlers(app)

    for router in (
        auth_router,
        users_router,
        devices_router,
        circles_router,
        items_router,
        expenses_router,
        spending_router,
        incomes_router,
        platform_admin_router,
        realtime_router,
        ui_router,
    ):
        app.include_router(router, prefix=API_PREFIX)

    @app.middleware("http")
    async def realtime_poke(request: Request, call_next: Callable[[Request], Awaitable[Response]]) -> Response:
        response = await call_next(request)
        # A successful write has committed by now: tell connected phones without waiting.
        if request.method in {"POST", "PUT", "PATCH", "DELETE"} and response.status_code < 400:
            hub.poke()
        return response

    @app.get("/api/health", tags=["health"])
    async def health() -> dict[str, str]:
        async with db.connection() as conn:
            await fetch_value(conn, "SELECT 1")
        return {"status": "ok"}

    return app


app = create_app()
