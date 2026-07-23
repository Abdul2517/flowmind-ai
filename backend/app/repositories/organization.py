"""
OrganizationRepository.

Organization is the tenant root — it doesn't have an organization_id to
scope by (it *is* the tenant), so it gets its own minimal repository rather
than extending BaseRepository.
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.user import Organization


class OrganizationRepository:
    def __init__(self, session: AsyncSession):
        self.session = session

    async def get_by_id(self, id: uuid.UUID) -> Organization | None:
        stmt = select(Organization).where(Organization.id == id)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def get_by_slug(self, slug: str) -> Organization | None:
        stmt = select(Organization).where(Organization.slug == slug)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def create(self, obj: Organization) -> Organization:
        self.session.add(obj)
        await self.session.flush()
        return obj