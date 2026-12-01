"""
AuthService — business logic for registration, login, and token refresh.

Design decision (Service Layer pattern): this class orchestrates repositories
and domain rules; it contains zero SQLAlchemy query syntax and zero
HTTPException. It depends only on repository interfaces and raises the
domain exceptions from core/exceptions.py. The API layer (Phase 3 endpoints,
below) is the only place that knows this is a web app at all.

Why registration creates an Organization AND a User atomically: a slug
collision or a duplicate email must roll back both inserts together, not
leave an orphaned organization with no user able to access it. Both writes
happen on the same AsyncSession, and the caller (the route handler, via
get_db) controls the commit — so either both succeed or neither does.

Interview framing: "The service layer holds business rules and depends on
repository abstractions, not concrete database calls. This means I can unit
test registration logic — including the 'duplicate email' rule — with an
in-memory fake repository, no database required, which is both faster and
more precisely targeted than an integration test for pure logic."
"""

import re
import uuid

from app.core.exceptions import AuthenticationError, ConflictError
from app.core.security import TokenType, create_token, decode_token, hash_password, verify_password, verify_token_type
from app.models.user import Organization, User, UserRole
from app.repositories.organization import OrganizationRepository
from app.repositories.user import UserRepository
from app.schemas.auth import TokenResponse, UserCreate, UserLogin


def _slugify(name: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
    return slug or "org"


class AuthService:
    def __init__(self, user_repo: UserRepository, org_repo: OrganizationRepository):
        self.user_repo = user_repo
        self.org_repo = org_repo

    async def register(self, data: UserCreate) -> tuple[User, Organization]:
        existing = await self.user_repo.get_by_email(data.email)
        if existing is not None:
            raise ConflictError(f"An account with email '{data.email}' already exists.")

        # Ensure slug uniqueness by appending a short suffix on collision, rather than
        # failing registration outright — a slug clash is an implementation detail the
        # user shouldn't have to resolve themselves (e.g. two different companies both
        # named "Acme" signing up independently).
        base_slug = _slugify(data.organization_name)
        slug = base_slug
        suffix = 1
        while await self.org_repo.get_by_slug(slug) is not None:
            suffix += 1
            slug = f"{base_slug}-{suffix}"

        organization = Organization(name=data.organization_name, slug=slug, plan="free")
        await self.org_repo.create(organization)

        user = User(
            organization_id=organization.id,
            email=data.email,
            hashed_password=hash_password(data.password),
            full_name=data.full_name,
            role=UserRole.ADMIN,  # the first user in a new org is always its admin
            is_active=True,
            is_verified=False,  # email verification flow is a future phase
        )
        await self.user_repo.create(user)

        return user, organization

    async def login(self, data: UserLogin) -> tuple[User, TokenResponse]:
        user = await self.user_repo.get_by_email(data.email)
        if user is None or user.hashed_password is None:
            # Same error for "no such user" and "OAuth-only account with no password" —
            # deliberately vague to avoid leaking which emails are registered.
            raise AuthenticationError("Invalid email or password.")
        if not verify_password(data.password, user.hashed_password):
            raise AuthenticationError("Invalid email or password.")
        if not user.is_active:
            raise AuthenticationError("This account has been deactivated.")

        tokens = self._issue_tokens(user)
        return user, tokens

    async def refresh(self, refresh_token: str) -> TokenResponse:
        try:
            payload = decode_token(refresh_token)
        except Exception as exc:  # jwt.PyJWTError and subclasses
            raise AuthenticationError("Invalid or expired refresh token.") from exc

        if not verify_token_type(payload, TokenType.REFRESH):
            raise AuthenticationError("Token is not a refresh token.")

        user_id = uuid.UUID(payload["sub"])
        organization_id = uuid.UUID(payload["org"])
        user = await self.user_repo.get_by_id(user_id, organization_id)
        if user is None or not user.is_active:
            raise AuthenticationError("Account no longer active.")

        return self._issue_tokens(user)

    def _issue_tokens(self, user: User) -> TokenResponse:
        claims = {"org": str(user.organization_id), "role": user.role.value}
        access = create_token(str(user.id), TokenType.ACCESS, extra_claims=claims)
        refresh = create_token(str(user.id), TokenType.REFRESH, extra_claims=claims)
        return TokenResponse(access_token=access, refresh_token=refresh)
