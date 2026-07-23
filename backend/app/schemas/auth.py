"""
Auth-related Pydantic schemas.

Design decision: these are deliberately separate from the SQLAlchemy models
(app/models/user.py). A model describes what's stored; a schema describes
what's exposed over the wire. Conflating them is a common mistake that either
leaks internal fields (hashed_password serialized in a response) or makes the
API brittle to schema changes (renaming a DB column breaks the public API).

UserCreate has its own password-confirmation-free design: we accept a single
`password` field and let the frontend handle "confirm password" as a pure UI
concern — the backend shouldn't care that the user typed it twice.
"""

import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, EmailStr, Field

from app.models.user import UserRole


class UserCreate(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    full_name: str = Field(min_length=1, max_length=255)
    organization_name: str = Field(min_length=1, max_length=255)


class UserLogin(BaseModel):
    email: EmailStr
    password: str


class UserResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)  # allows building directly from an ORM instance

    id: uuid.UUID
    email: str
    full_name: str
    role: UserRole
    organization_id: uuid.UUID
    is_active: bool
    is_verified: bool
    created_at: datetime


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"


class RefreshRequest(BaseModel):
    refresh_token: str
