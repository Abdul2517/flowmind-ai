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

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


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

    # --- Database ---
    POSTGRES_SERVER: str = "localhost"
    POSTGRES_PORT: int = 5432
    POSTGRES_USER: str = "flowmind"
    POSTGRES_PASSWORD: str = Field(..., min_length=8)
    POSTGRES_DB: str = "flowmind_ai"
    DATABASE_POOL_SIZE: int = 10
    DATABASE_MAX_OVERFLOW: int = 20

    @property
    def DATABASE_URI(self) -> str:
        return (
            f"postgresql+asyncpg://{self.POSTGRES_USER}:{self.POSTGRES_PASSWORD}"
            f"@{self.POSTGRES_SERVER}:{self.POSTGRES_PORT}/{self.POSTGRES_DB}"
        )

    # --- Redis / Celery ---
    REDIS_HOST: str = "localhost"
    REDIS_PORT: int = 6379
    REDIS_DB: int = 0

    @property
    def REDIS_URI(self) -> str:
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

    # --- Rate limiting ---
    RATE_LIMIT_PER_MINUTE: int = 60

    # --- File storage ---
    UPLOAD_MAX_SIZE_MB: int = 25
    UPLOAD_DIR: str = "/data/uploads"

    # --- Email (Contact System) ---
    SMTP_HOST: str = ""
    SMTP_PORT: int = 587
    SMTP_USERNAME: str = ""
    SMTP_PASSWORD: str = ""
    SMTP_FROM_EMAIL: str = "noreply@flowmind.ai"
    SMTP_USE_TLS: bool = True
    CONTACT_NOTIFICATION_EMAIL: str = ""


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

