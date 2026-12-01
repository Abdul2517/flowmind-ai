"""
Alembic environment — configured for async SQLAlchemy.

Why async here specifically: our engine (app/core/database.py) uses the
asyncpg driver, so migrations must run through an async connection too, or
Alembic would need a second, sync-only database URL just for migrations.
Using `run_sync` bridges Alembic's inherently synchronous migration API onto
our async engine — this is the standard pattern recommended by SQLAlchemy's
own docs for async projects, not a workaround specific to this codebase.
"""

import asyncio
from logging.config import fileConfig

from alembic import context
from sqlalchemy import pool
from sqlalchemy.ext.asyncio import async_engine_from_config

from app.core.config import get_settings
from app.models import Base  # imports every model via models/__init__.py

config = context.config
settings = get_settings()
# ConfigParser treats "%" as special, so escape it. URL-encoded passwords contain it.
config.set_main_option("sqlalchemy.url", settings.DATABASE_URI.replace("%", "%%"))

if config.config_file_name is not None:
    fileConfig(config.config_file_name)

target_metadata = Base.metadata


def run_migrations_offline() -> None:
    url = config.get_main_option("sqlalchemy.url")
    context.configure(
        url=url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        compare_type=True,  # detect column type changes, not just add/drop
    )
    with context.begin_transaction():
        context.run_migrations()


def do_run_migrations(connection) -> None:
    context.configure(connection=connection, target_metadata=target_metadata, compare_type=True)
    with context.begin_transaction():
        context.run_migrations()


async def run_migrations_online() -> None:
    connectable = async_engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,  # migrations are a one-shot process, no pooling benefit
    )
    async with connectable.connect() as connection:
        await connection.run_sync(do_run_migrations)
    await connectable.dispose()


if context.is_offline_mode():
    run_migrations_offline()
else:
    asyncio.run(run_migrations_online())
