"""
OrganizationService â€” business logic for team membership.

Two safety rules enforced here that aren't obvious from the schema alone:
  1. An admin cannot demote or deactivate themselves. Without this, a
     single-admin org could accidentally lock itself out entirely (no
     admin left to reverse the mistake) â€” a real footgun in any RBAC
     system with no "there must always be one admin" DB constraint.
  2. Duplicate email is checked globally (via UserRepository.get_by_email,
     not scoped to this org), because User.email is globally unique â€” the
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

