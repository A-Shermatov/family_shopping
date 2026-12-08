"""MySQL connection pool, explicit transactions and thin helpers over parametrized SQL.

Every query in the project goes through these helpers with ``%s`` placeholders,
so values are always sent separately from the SQL text.
"""

from collections.abc import AsyncIterator, Sequence
from contextlib import asynccontextmanager
from typing import Any

import aiomysql

from app.core.config import Settings

Params = Sequence[Any] | dict[str, Any] | None


class Database:
    def __init__(self) -> None:
        self._pool: aiomysql.Pool | None = None

    async def connect(self, settings: Settings) -> None:
        if self._pool is not None:
            return
        self._pool = await aiomysql.create_pool(
            host=settings.db_host,
            port=settings.db_port,
            user=settings.db_user,
            password=settings.db_password.get_secret_value(),
            db=settings.db_name,
            minsize=settings.db_pool_min,
            maxsize=settings.db_pool_max,
            autocommit=True,
            charset="utf8mb4",
            cursorclass=aiomysql.DictCursor,
            init_command="SET time_zone = '+00:00'",
            pool_recycle=3600,
        )

    async def disconnect(self) -> None:
        if self._pool is not None:
            self._pool.close()
            await self._pool.wait_closed()
            self._pool = None

    @property
    def pool(self) -> aiomysql.Pool:
        if self._pool is None:
            raise RuntimeError("Database pool is not initialised")
        return self._pool

    @asynccontextmanager
    async def connection(self) -> AsyncIterator[aiomysql.Connection]:
        """A pooled connection in autocommit mode, for reads."""
        async with self.pool.acquire() as conn:
            yield conn

    @asynccontextmanager
    async def transaction(self) -> AsyncIterator[aiomysql.Connection]:
        """BEGIN ... COMMIT, or ROLLBACK on any exception."""
        async with self.pool.acquire() as conn:
            await conn.begin()
            try:
                yield conn
            except BaseException:
                await conn.rollback()
                raise
            else:
                await conn.commit()


db = Database()


def placeholders(values: Sequence[Any]) -> str:
    """``%s, %s, %s`` for an IN (...) list. Values are still passed as params."""
    if not values:
        raise ValueError("IN list must not be empty")
    return ", ".join(["%s"] * len(values))


async def fetch_one(conn: aiomysql.Connection, sql: str, params: Params = None) -> dict[str, Any] | None:
    async with conn.cursor() as cur:
        await cur.execute(sql, params)
        return await cur.fetchone()


async def fetch_all(conn: aiomysql.Connection, sql: str, params: Params = None) -> list[dict[str, Any]]:
    async with conn.cursor() as cur:
        await cur.execute(sql, params)
        return list(await cur.fetchall())


async def fetch_value(conn: aiomysql.Connection, sql: str, params: Params = None) -> Any:
    row = await fetch_one(conn, sql, params)
    if row is None:
        return None
    return next(iter(row.values()))


async def execute(conn: aiomysql.Connection, sql: str, params: Params = None) -> int:
    """Run a statement and return the number of affected rows."""
    async with conn.cursor() as cur:
        await cur.execute(sql, params)
        return cur.rowcount


async def insert(conn: aiomysql.Connection, sql: str, params: Params = None) -> int:
    """Run an INSERT and return the generated id."""
    async with conn.cursor() as cur:
        await cur.execute(sql, params)
        return cur.lastrowid


async def execute_many(conn: aiomysql.Connection, sql: str, rows: Sequence[Sequence[Any]]) -> int:
    if not rows:
        return 0
    async with conn.cursor() as cur:
        await cur.executemany(sql, rows)
        return cur.rowcount
