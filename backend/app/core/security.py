"""
Password hashing and JWT token handling.

Design decisions:
  - bcrypt via passlib for password hashing (industry standard, adaptive cost
    factor, resistant to GPU brute-forcing). We never store or log plaintext
    passwords, and hashing happens at the service layer, never in the API layer.
  - Two-token scheme (short-lived access token + long-lived refresh token)
    instead of one long-lived token. If an access token leaks (e.g. via XSS or a
    logged request), the blast radius is capped at ACCESS_TOKEN_EXPIRE_MINUTES.
    The refresh token is stored httpOnly + rotated on use, so a stolen refresh
    token can be detected and revoked (see AuthService.refresh_tokens).

Common mistake this avoids: storing JWTs with no expiry, or using a single
long-lived token for both API calls and session refresh — that couples
"how long can this call authenticate" to "how long can this browser session
last," which forces a bad trade-off between security and UX.
"""

from datetime import datetime, timedelta, timezone
from enum import Enum
from typing import Any

import jwt
from passlib.context import CryptContext

from app.core.config import get_settings

settings = get_settings()
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")


class TokenType(str, Enum):
    ACCESS = "access"
    REFRESH = "refresh"


def hash_password(plain_password: str) -> str:
    return pwd_context.hash(plain_password)


def verify_password(plain_password: str, hashed_password: str) -> bool:
    return pwd_context.verify(plain_password, hashed_password)


def create_token(subject: str, token_type: TokenType, extra_claims: dict[str, Any] | None = None) -> str:
    now = datetime.now(timezone.utc)
    if token_type is TokenType.ACCESS:
        expire = now + timedelta(minutes=settings.ACCESS_TOKEN_EXPIRE_MINUTES)
    else:
        expire = now + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS)

    payload: dict[str, Any] = {
        "sub": subject,
        "type": token_type.value,
        "iat": now,
        "exp": expire,
    }
    if extra_claims:
        payload.update(extra_claims)

    return jwt.encode(payload, settings.SECRET_KEY, algorithm=settings.JWT_ALGORITHM)


def decode_token(token: str) -> dict[str, Any]:
    """Raises jwt.PyJWTError if a token is invalid, expired or incomplete. Callers return a 401."""
    return jwt.decode(
        token,
        settings.SECRET_KEY,
        algorithms=[settings.JWT_ALGORITHM],
        options={"require": ["exp", "sub", "type"]},
    )


def verify_token_type(payload: dict[str, Any], expected: TokenType) -> bool:
    return payload.get("type") == expected.value
