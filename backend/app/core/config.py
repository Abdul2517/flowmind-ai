"""
Application configuration.

Design decision: we use pydantic-settings instead of raw os.environ calls or a
plain .env parser. This gives us three things a hand-rolled config module does not:
    1. Type coercion + validation at process startup (fail fast, not at 2am in prod).
    2. A single source of truth that is import-able and mockable in tests.
    3. Free documentation â€” every setting is declared once with its type and default.

Common mistake this avoids: scattering os.getenv("SOME_KEY") calls across the
codebase. That pattern means a missing env var blows up deep inside a request
handler instead of at startup, and there is no single place to see what
configuration the app actually needs.
"""

from functools import lru_cache
from typing import List, Literal
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


def _to_asyncpg_url(url: str) -> str:
    """Convert a standard Postgres URL into one the asyncpg driver accepts.

    Hosted providers add libpq options such as sslmode and channel_binding.
    asyncpg rejects those names, so sslmode becomes ssl and channel_binding
    is removed.
    """
    parts = urlsplit(url.strip())
    if parts.scheme not in {"postgres", "postgresql", "postgresql+asyncpg"}:
        raise ValueError("DATABASE_URL must be a PostgreSQL URL.")
    query = []
    for key, value in parse_qsl(parts.query, keep_blank_values=True):
        if key == "sslmode":
            query.append(("ssl", value))
        elif key != "channel_binding":
            query.append((key, value))
    return urlunsplit(("postgresql+asyncpg", parts.netloc, parts.path, urlencode(query), ""))


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore",
    )

    # --- Application ---
    PROJECT_NAME: str = "AI Automation"
    API_V1_PREFIX: str = "/api/v1"
    ENVIRONMENT: Literal["development", "staging", "production"] = "development"
    DEBUG: bool = False

    # --- Security ---
    SECRET_KEY: str = Field(..., min_length=32)
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 30
    REFRESH_TOKEN_EXPIRE_DAYS: int = 7

    # --- CORS ---
    # Stored as a raw string, not List[AnyHttpUrl]. Reason: pydantic-settings treats any
    # list/complex-typed field as JSON and tries to json.loads() the raw env value BEFORE
    # any field_validator runs â€” so a plain comma-separated string like
    # "http://localhost:3000,http://localhost:5173" crashes at the settings-source level,
    # never even reaching a validator that could reformat it. Keeping this as a plain str
    # and exposing a computed property sidesteps that entirely and is the pattern
    # pydantic-settings' own docs recommend for comma-separated env lists.
    BACKEND_CORS_ORIGINS: str = ""

    @property
    def cors_origins_list(self) -> List[str]:
        if not self.BACKEND_CORS_ORIGINS:
            return []
        return [origin.strip() for origin in self.BACKEND_CORS_ORIGINS.split(",") if origin.strip()]

    # --- Platform administration ---
    # Comma-separated user IDs allowed to read contact inquiries, which belong to
    # the platform and not to any organization. An organization's ADMIN role must
    # never grant access, because anyone who registers becomes an ADMIN. IDs are
    # used instead of emails because email addresses aren't verified yet.
    PLATFORM_ADMIN_USER_IDS: str = ""

    @property
    def platform_admin_ids(self) -> set[str]:
        return {v.strip().lower() for v in self.PLATFORM_ADMIN_USER_IDS.split(",") if v.strip()}

    # --- Database ---
    # Hosted providers usually supply a single URL. When set, it takes priority
    # over the individual POSTGRES_* values below.
    DATABASE_URL: str | None = None
    POSTGRES_SERVER: str = "localhost"
    POSTGRES_PORT: int = 5432
    POSTGRES_USER: str = "flowmind"
    POSTGRES_PASSWORD: str = Field(default="", repr=False)
    POSTGRES_DB: str = "flowmind_ai"
    DATABASE_POOL_SIZE: int = 10
    DATABASE_MAX_OVERFLOW: int = 20
    # Open a new connection for each session instead of keeping a pool. Use this on
    # serverless hosts, where instances start and stop often and each would hold its own pool.
    DATABASE_USE_NULL_POOL: bool = False

    @property
    def DATABASE_URI(self) -> str:
        if self.DATABASE_URL:
            return _to_asyncpg_url(self.DATABASE_URL)
        return (
            f"postgresql+asyncpg://{self.POSTGRES_USER}:{self.POSTGRES_PASSWORD}"
            f"@{self.POSTGRES_SERVER}:{self.POSTGRES_PORT}/{self.POSTGRES_DB}"
        )

    # --- Redis / Celery ---
    REDIS_HOST: str = "localhost"
    REDIS_PORT: int = 6379
    REDIS_DB: int = 0
    REDIS_URL: str | None = None  # full URL from a hosted provider; takes priority over REDIS_*

    @property
    def REDIS_URI(self) -> str:
        if self.REDIS_URL:
            return self.REDIS_URL
        return f"redis://{self.REDIS_HOST}:{self.REDIS_PORT}/{self.REDIS_DB}"

    CELERY_BROKER_URL: str | None = None
    CELERY_RESULT_BACKEND: str | None = None

    @field_validator("CELERY_BROKER_URL", "CELERY_RESULT_BACKEND", mode="before")
    @classmethod
    def default_celery_urls(cls, v: str | None, info) -> str:
        return v or None  # resolved lazily in workers/celery_app.py using REDIS_URI

    # --- AI Providers (keys are per-organization at runtime; these are platform defaults) ---
    OPENAI_API_KEY: str | None = None
    ANTHROPIC_API_KEY: str | None = None
    GOOGLE_AI_API_KEY: str | None = None
    GROQ_API_KEY: str | None = None

    # Model names are settings so a retired model doesn't need a code change.
    DEFAULT_AI_PROVIDER: Literal["groq", "openai", "anthropic"] = "groq"
    OPENAI_MODEL: str = "gpt-4o-mini"
    ANTHROPIC_MODEL: str = "claude-haiku-5-5"
    GROQ_MODEL: str = "openai/gpt-oss-120b"
    AI_TIMEOUT_SECONDS: float = 30.0
    # Reasoning models can use part of this limit before they write the answer.
    AI_MAX_OUTPUT_TOKENS: int = 2048

    # --- Workflow execution ---
    # "celery" queues runs for a worker. "inline" runs them within the API request,
    # for hosts that can't keep a worker process running.
    EXECUTION_MODE: Literal["celery", "inline"] = "celery"
    MAX_RUNS_PER_ORG_PER_DAY: int = Field(default=20, ge=1)
    MAX_RUNS_TOTAL_PER_DAY: int = Field(default=200, ge=1)
    MAX_TRIGGER_PAYLOAD_BYTES: int = Field(default=20_000, ge=1)

    # Off by default: workflow authors choose the URL, so on a public deployment
    # this would let any registered user reach the server's private network.
    ALLOW_HTTP_REQUEST_NODES: bool = False

    # --- Rate limiting ---
    # Header that holds the visitor's IP address. Leave empty unless the host always
    # replaces this header. On Vercel, use x-forwarded-for. See core/rate_limit.py.
    CLIENT_IP_HEADER: str = ""
    RATE_LIMIT_PER_MINUTE: int = 60

    # --- File storage ---
    UPLOAD_MAX_SIZE_MB: int = 25
    UPLOAD_DIR: str = "/data/uploads"

    # --- Contact form ---
    # Off by default. The site has no contact page, and this endpoint lets anyone
    # submit personal details without logging in.
    ENABLE_CONTACT_FORM: bool = False

    # --- Email (Contact System) ---
    SMTP_HOST: str = ""
    SMTP_PORT: int = 587
    SMTP_USERNAME: str = ""
    SMTP_PASSWORD: str = ""
    SMTP_FROM_EMAIL: str = "noreply@flowmind.ai"
    SMTP_USE_TLS: bool = True
    CONTACT_NOTIFICATION_EMAIL: str = ""


    @model_validator(mode="after")
    def check_database_settings(self) -> "Settings":
        if self.DATABASE_URL:
            _to_asyncpg_url(self.DATABASE_URL)  # fail at startup, not on the first query
        elif len(self.POSTGRES_PASSWORD) < 8:
            raise ValueError("Set DATABASE_URL, or a POSTGRES_PASSWORD of at least 8 characters.")
        return self


@lru_cache
def get_settings() -> Settings:
    """
    Cached settings accessor.

    lru_cache means Settings() is constructed exactly once per process and reused
    on every subsequent call/import, instead of re-parsing the environment on every
    request. This is also what makes it trivial to override in tests via
    app.dependency_overrides[get_settings].
    """
    return Settings()

