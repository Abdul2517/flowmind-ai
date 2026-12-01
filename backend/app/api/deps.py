"""
Shared FastAPI dependencies: current-user resolution and RBAC.

Design decision (RBAC as a dependency, not a decorator): `require_role(...)`
is called at route-definition time and returns an async function FastAPI
treats like any other dependency. This means:
  1. It shows up correctly in the generated OpenAPI/Swagger docs as a
     security requirement on that specific route.
  2. It composes with other dependencies naturally (e.g. get_current_user
     runs first, require_role builds on its result) via FastAPI's own
     dependency graph, no custom decorator/middleware machinery needed.
  3. It fails closed: a route that forgets to declare it has no access
     control, which is a visible, reviewable omission in the route
     signature — not a silently-misconfigured middleware exclusion list.

Alternative considered: Django-style decorators (@require_role(ADMIN)).
Rejected because FastAPI's dependency injection is the framework-idiomatic
mechanism, and decorators would not integrate with the OpenAPI schema
generation the way declared dependencies do.
"""

import uuid

from fastapi import Depends, Header
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings, get_settings
from app.core.database import get_db
from app.core.exceptions import AuthenticationError, AuthorizationError
from app.core.security import TokenType, decode_token, verify_token_type
from app.models.user import User, UserRole
from app.repositories.user import UserRepository


async def get_current_user(
    authorization: str = Header(default=""),
    db: AsyncSession = Depends(get_db),
) -> User:
    if not authorization.startswith("Bearer "):
        raise AuthenticationError("Missing or malformed Authorization header.")
    token = authorization.removeprefix("Bearer ").strip()

    try:
        payload = decode_token(token)
    except Exception as exc:
        raise AuthenticationError("Invalid or expired access token.") from exc

    if not verify_token_type(payload, TokenType.ACCESS):
        raise AuthenticationError("Token is not an access token.")

    user_id = uuid.UUID(payload["sub"])
    organization_id = uuid.UUID(payload["org"])

    user_repo = UserRepository(db)
    user = await user_repo.get_by_id(user_id, organization_id)
    if user is None or not user.is_active:
        raise AuthenticationError("Account no longer active.")

    return user


async def require_platform_admin(
    current_user: User = Depends(get_current_user),
    settings: Settings = Depends(get_settings),
) -> User:
    """Allow only explicitly listed platform operators.

    This is separate from require_role(ADMIN), which only means "admin of their
    own organization". If no IDs are configured, nobody gets access.
    """
    if str(current_user.id).lower() not in settings.platform_admin_ids:
        raise AuthorizationError("Platform administrator access is required.")
    return current_user


def require_role(*allowed_roles: UserRole):
    """
    Usage: `current_user: User = Depends(require_role(UserRole.ADMIN, UserRole.MANAGER))`

    Returns a dependency function (not itself a dependency) so it can be
    parameterized per-route with the specific roles that route allows.
    """

    async def _check(current_user: User = Depends(get_current_user)) -> User:
        if current_user.role not in allowed_roles:
            raise AuthorizationError(
                f"Role '{current_user.role.value}' is not permitted to perform this action."
            )
        return current_user

    return _check
