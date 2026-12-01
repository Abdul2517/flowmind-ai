"""
Database engine and session management.

Design decision: async SQLAlchemy (asyncpg driver) instead of sync SQLAlchemy.
FastAPI is an ASGI framework built on asyncio; a sync DB driver would block the
event loop on every query unless every call is wrapped in a threadpool (what
FastAPI does automatically for sync-def routes, at a throughput cost). Since this
platform's core value prop is running many concurrent workflow executions and
API calls, async I/O all the way down avoids that ceiling.

Trade-off: async SQLAlchemy has a smaller ecosystem of examples than sync, and
you must be disciplined about not sharing a session across concurrent tasks.
We accept that cost for the throughput headroom.
"""

from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.orm import DeclarativeBase
from sqlalchemy.pool import NullPool

from app.core.config import get_settings

settings = get_settings()

if settings.DATABASE_USE_NULL_POOL:
    _pool_options = {"poolclass": NullPool}
else:
    _pool_options = {
        "pool_size": settings.DATABASE_POOL_SIZE,
        "max_overflow": settings.DATABASE_MAX_OVERFLOW,
        "pool_pre_ping": True,  # detects stale connections (e.g. after DB failover) before use
    }

engine = create_async_engine(settings.DATABASE_URI, echo=settings.DEBUG, **_pool_options)

AsyncSessionLocal = async_sessionmaker(
    bind=engine,
    class_=AsyncSession,
    expire_on_commit=False,  # allows accessing ORM attrs after commit, needed for response serialization
    autoflush=False,
)


class Base(DeclarativeBase):
    """Declarative base for all ORM models. One shared metadata object for Alembic autogenerate."""
    pass


async def get_db() -> AsyncGenerator[AsyncSession, None]:
    """
    FastAPI dependency that yields a request-scoped session and guarantees cleanup.

    One session per request (not per app, not per call) is the standard SQLAlchemy
    unit-of-work pattern: it lets multiple repository calls within a single request
    share one transaction, so a service method that writes to two tables either
    commits both or rolls back both.
    """
    async with AsyncSessionLocal() as session:
        try:
            yield session
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()


@asynccontextmanager
async def get_db_context() -> AsyncGenerator[AsyncSession, None]:
    """Same pattern as get_db, usable outside of FastAPI's DI system â€” e.g. inside a long-lived
    async process that shares this module's event loop with the rest of the app."""
    async with AsyncSessionLocal() as session:
        try:
            yield session
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()


@asynccontextmanager
async def get_task_db_context() -> AsyncGenerator[AsyncSession, None]:
    """
    Session factory for Celery tasks specifically â€” NOT the same as get_db_context.

    Why this exists as a separate function: a Celery task calls `asyncio.run(...)`,
    which creates a brand-new event loop every single invocation. The module-level
    `engine` above is a long-lived asyncpg connection pool created once, on whichever
    loop happened to be running at import time. asyncpg connections are bound to the
    event loop they were opened on â€” reusing that pool from a *different* loop
    (which is exactly what happens on the second, third, Nth task a Celery worker
    processes) raises a real, reproducible "attached to a different loop" error.

    The fix: build a fresh engine (with NullPool â€” no connections held open between
    calls, since a Celery task is not a high-frequency hot path the way an API
    request is) scoped to this one task invocation, and dispose it before returning.
    This guarantees every connection this engine ever opens is opened and closed on
    the same loop. The small per-task connection-setup cost is the right trade-off
    for correctness here â€” the alternative (a shared pool that intermittently breaks
    on the Nth task) is a production incident waiting to happen, not a style choice.
    """
    task_engine = create_async_engine(settings.DATABASE_URI, poolclass=NullPool, echo=settings.DEBUG)
    task_session_maker = async_sessionmaker(bind=task_engine, class_=AsyncSession, expire_on_commit=False)

    try:
        async with task_session_maker() as session:
            try:
                yield session
            except Exception:
                await session.rollback()
                raise
            finally:
                await session.close()
    finally:
        await task_engine.dispose()

