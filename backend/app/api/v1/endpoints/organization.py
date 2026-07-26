"""
Organization member endpoints.

Invite, role changes, and deactivation are Admin-only. Listing the team is
open to any authenticated user in the org â€” a Viewer should be able to see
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

