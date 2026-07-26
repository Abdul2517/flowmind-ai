# FlowMind AI - Phase 4.5 file setup (team invite flow)

$content = @'
"""
Organization member schemas.

MemberInvite requires the admin to set an initial password directly rather
than the system generating and emailing one — see services/organization_service.py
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

'@
Set-Content -Path "backend\app\schemas\organization.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\schemas\organization.py"

$content = @'
"""
OrganizationService — business logic for team membership.

Two safety rules enforced here that aren't obvious from the schema alone:
  1. An admin cannot demote or deactivate themselves. Without this, a
     single-admin org could accidentally lock itself out entirely (no
     admin left to reverse the mistake) — a real footgun in any RBAC
     system with no "there must always be one admin" DB constraint.
  2. Duplicate email is checked globally (via UserRepository.get_by_email,
     not scoped to this org), because User.email is globally unique — the
     same email can't be invited into a second org even if it's not yet
     a member of this one.
"""

import uuid

from app.core.exceptions import ConflictError, NotFoundError, ValidationError
from app.core.security import hash_password
from app.models.user import User, UserRole
from app.repositories.user import UserRepository
from app.schemas.organization import MemberInvite


class OrganizationService:
    def __init__(self, user_repo: UserRepository):
        self.user_repo = user_repo

    async def invite_member(self, data: MemberInvite, organization_id: uuid.UUID) -> User:
        existing = await self.user_repo.get_by_email(data.email)
        if existing is not None:
            raise ConflictError(f"An account with email '{data.email}' already exists.")

        member = User(
            organization_id=organization_id,
            email=data.email,
            hashed_password=hash_password(data.temporary_password),
            full_name=data.full_name,
            role=data.role,
            is_active=True,
            is_verified=False,
        )
        return await self.user_repo.create(member)

    async def list_members(self, organization_id: uuid.UUID) -> list[User]:
        return await self.user_repo.list(organization_id, limit=200)

    async def update_role(
        self, target_user_id: uuid.UUID, new_role: UserRole, organization_id: uuid.UUID, acting_user: User
    ) -> User:
        if target_user_id == acting_user.id and new_role != UserRole.ADMIN:
            raise ValidationError("Admins cannot demote themselves. Ask another admin to change your role.")

        target = await self.user_repo.get_by_id(target_user_id, organization_id)
        if target is None:
            raise NotFoundError(f"Team member '{target_user_id}' not found.")

        target.role = new_role
        return await self.user_repo.update(target)

    async def deactivate_member(
        self, target_user_id: uuid.UUID, organization_id: uuid.UUID, acting_user: User
    ) -> None:
        if target_user_id == acting_user.id:
            raise ValidationError("Admins cannot deactivate themselves. Ask another admin to do this.")

        target = await self.user_repo.get_by_id(target_user_id, organization_id)
        if target is None:
            raise NotFoundError(f"Team member '{target_user_id}' not found.")

        target.is_active = False
        await self.user_repo.update(target)

'@
Set-Content -Path "backend\app\services\organization_service.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\organization_service.py"

$content = @'
"""
Organization member endpoints.

Invite, role changes, and deactivation are Admin-only. Listing the team is
open to any authenticated user in the org — a Viewer should be able to see
who's on their team even though they can't manage it.
"""

import uuid

from fastapi import APIRouter, Depends, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_role
from app.core.database import get_db
from app.models.user import User, UserRole
from app.repositories.user import UserRepository
from app.schemas.organization import MemberInvite, MemberResponse, MemberRoleUpdate
from app.services.organization_service import OrganizationService

router = APIRouter(prefix="/organizations", tags=["organization"])

_admin_only = require_role(UserRole.ADMIN)


def get_organization_service(db: AsyncSession = Depends(get_db)) -> OrganizationService:
    return OrganizationService(UserRepository(db))


@router.post("/members", response_model=MemberResponse, status_code=status.HTTP_201_CREATED)
async def invite_member(
    data: MemberInvite,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_admin_only),
    service: OrganizationService = Depends(get_organization_service),
) -> User:
    member = await service.invite_member(data, current_user.organization_id)
    await db.commit()
    return member


@router.get("/members", response_model=list[MemberResponse])
async def list_members(
    current_user: User = Depends(get_current_user),
    service: OrganizationService = Depends(get_organization_service),
) -> list[User]:
    return await service.list_members(current_user.organization_id)


@router.patch("/members/{user_id}/role", response_model=MemberResponse)
async def update_member_role(
    user_id: uuid.UUID,
    data: MemberRoleUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_admin_only),
    service: OrganizationService = Depends(get_organization_service),
) -> User:
    member = await service.update_role(user_id, data.role, current_user.organization_id, current_user)
    await db.commit()
    return member


@router.delete("/members/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
async def deactivate_member(
    user_id: uuid.UUID,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_admin_only),
    service: OrganizationService = Depends(get_organization_service),
) -> None:
    await service.deactivate_member(user_id, current_user.organization_id, current_user)
    await db.commit()

'@
Set-Content -Path "backend\app\api\v1\endpoints\organization.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\endpoints\organization.py"

$content = @'
"""
v1 API router — aggregates every endpoint module under one prefix.

Why a dedicated aggregator instead of including each endpoint router
directly in main.py: as Phase 4/5 add workflows, templates, executions,
contact, etc., main.py should not grow a new `app.include_router(...)` line
per feature. This file is the one place that lists "what exists in the API
today" — main.py just mounts this one router once.
"""

from fastapi import APIRouter

from app.api.v1.endpoints import auth, organization, templates, workflows

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(organization.router)
api_router.include_router(templates.router)
api_router.include_router(workflows.router)

'@
Set-Content -Path "backend\app\api\v1\router.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\router.py"

