"""
Application configuration.

Design decision: we use pydantic-settings instead of raw os.environ calls or
a plain .env parser. This gives us three things a hand-rolled config module
does not: type coercion + validation at process startup (fail fast, not at
2am in prod); a single source of truth that is import-able and mockable in
tests; and free documentation — every setting is declared once with its
type and default.
"""

from functools import lru_cache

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
    ENVIRONMENT: str = "development"
    DEBUG: bool = False

    # --- Security ---
    SECRET_KEY: str = Field(..., min_length=32)
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 30
    REFRESH_TOKEN_EXPIRE_DAYS: int = 7

    # --- CORS ---
    BACKEND_CORS_ORIGINS: str = ""

    @property
    def cors_origins_list(self) -> list[str]:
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
    # Managed Postgres providers (Neon, Render, Railway, etc.) require TLS on
    # every connection; local Docker Postgres doesn't have TLS configured at
    # all. This flag switches between them rather than hardcoding one — set
    # DATABASE_SSL=true in any hosted environment, leave it false locally.
    DATABASE_SSL: bool = False

    @property
    def DATABASE_URI(self) -> str:
        base = (
            f"postgresql+asyncpg://{self.POSTGRES_USER}:{self.POSTGRES_PASSWORD}"
            f"@{self.POSTGRES_SERVER}:{self.POSTGRES_PORT}/{self.POSTGRES_DB}"
        )
        # asyncpg's URL parsing expects `ssl=require`, NOT the libpq-style
        # `sslmode=require` that providers like Neon show in their copy-paste
        # connection strings — using the wrong param name here silently fails
        # to enable TLS rather than raising a clear error, which is exactly
        # the kind of bug that's invisible until it isn't.
        return f"{base}?ssl=require" if self.DATABASE_SSL else base

    # --- Redis / Celery ---
    REDIS_HOST: str = "localhost"
    REDIS_PORT: int = 6379
    REDIS_DB: int = 0
    REDIS_USERNAME: str = ""
    REDIS_PASSWORD: str = ""
    REDIS_SSL: bool = False

    @property
    def REDIS_URI(self) -> str:
        scheme = "rediss" if self.REDIS_SSL else "redis"
        auth = ""
        if self.REDIS_PASSWORD:
            auth = f"{self.REDIS_USERNAME}:{self.REDIS_PASSWORD}@" if self.REDIS_USERNAME else f":{self.REDIS_PASSWORD}@"
        return f"{scheme}://{auth}{self.REDIS_HOST}:{self.REDIS_PORT}/{self.REDIS_DB}"

    CELERY_BROKER_URL: str | None = None
    CELERY_RESULT_BACKEND: str | None = None

    # --- AI Providers ---
    OPENAI_API_KEY: str | None = None
    ANTHROPIC_API_KEY: str | None = None
    GOOGLE_AI_API_KEY: str | None = None

    # --- Rate limiting ---
    RATE_LIMIT_PER_MINUTE: int = 60

    # --- File storage ---
    UPLOAD_MAX_SIZE_MB: int = 25
    UPLOAD_DIR: str = "/data/uploads"

    # --- Email ---
    SMTP_HOST: str = ""
    SMTP_PORT: int = 587
    SMTP_USERNAME: str = ""
    SMTP_PASSWORD: str = ""
    SMTP_FROM_EMAIL: str = "noreply@aiautomation.dev"
    SMTP_USE_TLS: bool = True
    CONTACT_NOTIFICATION_EMAIL: str = ""

    # --- OAuth ---
    GOOGLE_OAUTH_CLIENT_ID: str | None = None
    GOOGLE_OAUTH_CLIENT_SECRET: str | None = None


@lru_cache
def get_settings() -> Settings:
    return Settings()
