"""
Application exception hierarchy.

Design decision: services raise these domain exceptions, never HTTPException
directly. HTTPException is a FastAPI/Starlette concept â€” importing it into
the service layer would couple business logic to the web framework, making
services impossible to reuse from a Celery task or a CLI script (both real
future needs: Celery executes workflows, and a management CLI is a common
ops requirement). A single exception handler in main.py (Phase 3, below)
translates these into the correct HTTP status once, at the boundary.

This is the same reasoning as the Repository Pattern: keep framework
concerns at the edges, keep the middle framework-agnostic.
"""


class AppError(Exception):
    """Base class for all domain-level errors."""


class AuthenticationError(AppError):
    """Invalid credentials, expired/invalid token, etc. Maps to HTTP 401."""


class AuthorizationError(AppError):
    """Authenticated, but not permitted to perform this action. Maps to HTTP 403."""


class NotFoundError(AppError):
    """Requested resource does not exist (or isn't visible to this tenant). Maps to HTTP 404."""


class ConflictError(AppError):
    """Request conflicts with existing state, e.g. duplicate email. Maps to HTTP 409."""


class ValidationError(AppError):
    """Domain-level validation failure not caught by Pydantic. Maps to HTTP 422."""


class RateLimitError(AppError):
    """A usage limit has been reached. Maps to HTTP 429."""


class ExternalServiceError(AppError):
    """A third-party service failed or returned an unusable response. Maps to HTTP 502."""


class ConfigurationError(AppError):
    """
    A node requires external configuration (AI provider key, webhook URL,
    SMTP credentials) that isn't set. Raised instead of silently succeeding
    or fabricating a result â€” an unconfigured integration is a real failure
    state a workflow author needs to see and fix, not a false positive.
    """

