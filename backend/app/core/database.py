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

from app.core.config import get_settings

settings = get_settings()

engine = create_async_engine(
    settings.DATABASE_URI,
    pool_size=settings.DATABASE_POOL_SIZE,
    max_overflow=settings.DATABASE_MAX_OVERFLOW,
    pool_pre_ping=True,  # detects stale connections (e.g. after DB failover) before use
    echo=settings.DEBUG,
)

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
    """Same pattern as get_db, usable outside of FastAPI's DI system — e.g. inside Celery tasks."""
    async with AsyncSessionLocal() as session:
        try:
            yield session
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()
