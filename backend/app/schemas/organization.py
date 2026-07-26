"""
Organization member schemas.

MemberInvite requires the admin to set an initial password directly rather
than the system generating and emailing one â€” see services/organization_service.py
docstring for why. The new member is expected to log in and can change their
password afterward (password-change endpoint is a natural follow-up, not
built here to keep this phase focused on membership + roles specifically).
"""

import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, EmailStr, Field

from app.models.user import UserRole


class MemberInvite(BaseModel):
    email: EmailStr
    full_name: str = Field(min_length=1, max_length=255)
    temporary_password: str = Field(min_length=8, max_length=128)
    role: UserRole = UserRole.EMPLOYEE


class MemberRoleUpdate(BaseModel):
    role: UserRole


class MemberResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    email: str
    full_name: str
    role: UserRole
    is_active: bool
    is_verified: bool
    created_at: datetime

