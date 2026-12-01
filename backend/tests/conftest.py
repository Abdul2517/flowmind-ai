"""Test setup.

Set TEST_DATABASE_URL to a disposable Postgres database whose name ends in
"_test". Tables are emptied before every API test, so any other name is refused.
"""

import os
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlsplit

import pytest
import pytest_asyncio

_url = os.environ.get("TEST_DATABASE_URL", "")
if not urlsplit(_url).path.endswith("_test"):
    pytest.exit("Set TEST_DATABASE_URL to a disposable database whose name ends in '_test'.", returncode=2)

# Environment variables take priority over .env. Set them before importing the app.
os.environ.update(
    DATABASE_URL=_url,
    SECRET_KEY="test-only-secret-key-0123456789abcdef",
    ENVIRONMENT="development",
    DEBUG="false",
    CLIENT_IP_HEADER="",
    ENABLE_CONTACT_FORM="true",  # off by default; turned on here to test its access rules
    EXECUTION_MODE="inline",
    PLATFORM_ADMIN_USER_IDS="",
    GROQ_API_KEY="",
    OPENAI_API_KEY="",
    ANTHROPIC_API_KEY="",
    SMTP_HOST="",
    CONTACT_NOTIFICATION_EMAIL="",
)

from httpx import ASGITransport, AsyncClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from app.core.config import get_settings  # noqa: E402
from app.core.database import AsyncSessionLocal, engine  # noqa: E402
from app.core.rate_limit import limiter  # noqa: E402
from app.main import app  # noqa: E402
from scripts.seed_templates import seed_templates  # noqa: E402

BACKEND = Path(__file__).resolve().parents[1]


@pytest_asyncio.fixture(scope="session", loop_scope="session")
async def database():
    subprocess.run(
        [sys.executable, "-m", "alembic", "-c", "database/alembic.ini", "upgrade", "head"],
        cwd=BACKEND.parent,
        env={**os.environ, "PYTHONPATH": str(BACKEND)},
        check=True,
    )
    await seed_templates()
    yield
    await engine.dispose()


@pytest_asyncio.fixture(loop_scope="session")
async def client(database):
    async with AsyncSessionLocal() as session:
        await session.execute(text("TRUNCATE organizations, contact_inquiries CASCADE"))
        await session.commit()
    limiter.enabled = False
    limiter.reset()
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as http:
        yield http
    app.dependency_overrides.clear()
    limiter.enabled = True
    limiter.reset()


@pytest.fixture
def override_settings():
    def apply(**values):
        changed = get_settings().model_copy(update=values)
        app.dependency_overrides[get_settings] = lambda: changed
        return changed

    return apply
