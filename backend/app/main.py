"""
FastAPI application entrypoint.

Design decision: domain exceptions (core/exceptions.py) are translated to
HTTP responses in exactly one place â€” these handlers â€” rather than every
route catching and re-raising as HTTPException. This keeps that
web-framework-specific translation out of the service layer entirely (see
services/auth_service.py docstring) and guarantees consistent error response
shape across every endpoint in the app, present and future.
"""

from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from slowapi import _rate_limit_exceeded_handler
from slowapi.errors import RateLimitExceeded

from app.core.config import get_settings
from app.core.exceptions import (
    AppError,
    AuthenticationError,
    AuthorizationError,
    ConfigurationError,
    ConflictError,
    ExternalServiceError,
    NotFoundError,
    RateLimitError,
    ValidationError,
)
from app.core.rate_limit import limiter

settings = get_settings()

# Rate limiter keyed by client IP, applied selectively via @limiter.limit(...) on
# individual routes (currently just the public contact form) rather than globally.
# Authenticated routes already require a valid JWT â€” a much stronger gate than
# IP throttling â€” so blanket rate limiting there would add overhead without a
# meaningful security gain. It matters most on the one write endpoint that has
# no auth at all.
app = FastAPI(
    title=settings.PROJECT_NAME,
    version="0.1.0",
    openapi_url=f"{settings.API_V1_PREFIX}/openapi.json",
    docs_url=f"{settings.API_V1_PREFIX}/docs",
)
app.state.limiter = limiter
app.add_exception_handler(RateLimitExceeded, _rate_limit_exceeded_handler)

if settings.cors_origins_list:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins_list,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

_ERROR_STATUS_MAP: dict[type[AppError], int] = {
    AuthenticationError: status.HTTP_401_UNAUTHORIZED,
    AuthorizationError: status.HTTP_403_FORBIDDEN,
    NotFoundError: status.HTTP_404_NOT_FOUND,
    ConflictError: status.HTTP_409_CONFLICT,
    ValidationError: status.HTTP_422_UNPROCESSABLE_CONTENT,
    ConfigurationError: status.HTTP_424_FAILED_DEPENDENCY,
    RateLimitError: status.HTTP_429_TOO_MANY_REQUESTS,
    ExternalServiceError: status.HTTP_502_BAD_GATEWAY,
}


@app.exception_handler(AppError)
async def app_error_handler(request: Request, exc: AppError) -> JSONResponse:
    status_code = _ERROR_STATUS_MAP.get(type(exc), status.HTTP_500_INTERNAL_SERVER_ERROR)
    return JSONResponse(status_code=status_code, content={"detail": str(exc)})


@app.get("/health", tags=["health"])
async def health_check() -> dict[str, str]:
    return {"status": "ok"}


from app.api.v1.router import api_router  # noqa: E402 â€” imported after `app` exists to avoid circular import risk

app.include_router(api_router, prefix=settings.API_V1_PREFIX)

