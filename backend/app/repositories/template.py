"""
TemplateRepository.

Templates are platform-wide catalog data, not tenant data â€” every
organization sees the same template list. This is the second (and last,
for now) legitimate use of a non-tenant-scoped repository, alongside
ContactInquiry. Unlike ContactInquiry it doesn't extend GlobalRepository's
generic CRUD because templates are read-only from the API (see
schemas/template.py) â€” this class only exposes read methods on purpose,
so there's no `create`/`update` here for a route to accidentally call.
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.platform import Template


class TemplateRepository:
    def __init__(self, session: AsyncSession):
        self.session = session

    async def list_active(self) -> list[Template]:
        stmt = select(Template).where(Template.is_active.is_(True)).order_by(Template.name)
        result = await self.session.execute(stmt)
        return list(result.scalars().all())

    async def get_by_slug(self, slug: str) -> Template | None:
        stmt = select(Template).where(Template.slug == slug)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def get_by_id(self, id: uuid.UUID) -> Template | None:
        stmt = select(Template).where(Template.id == id)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

