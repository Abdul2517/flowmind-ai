"""
WorkflowRepository.

get_by_id_with_nodes uses selectinload to eagerly fetch a workflow's nodes
in the same round trip. Plain BaseRepository.get_by_id would leave `.nodes`
unloaded, and accessing it later outside an active session (e.g. during
Pydantic serialization after the session context has closed) raises
SQLAlchemy's MissingGreenlet/DetachedInstance error under async â€” this is a
common async-ORM footgun, so the eager-load path is the one the workflow
detail endpoint uses deliberately, not an oversight.

list() intentionally overrides the base implementation to also exclude
soft-deleted workflows (is_deleted) â€” BaseRepository's generic list() has
no concept of soft delete since not every model has that column.
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.models.workflow import Workflow
from app.repositories.base import BaseRepository


class WorkflowRepository(BaseRepository[Workflow]):
    def __init__(self, session: AsyncSession):
        super().__init__(Workflow, session)

    async def get_by_id_with_nodes(self, id: uuid.UUID, organization_id: uuid.UUID) -> Workflow | None:
        stmt = (
            select(Workflow)
            .where(Workflow.id == id, Workflow.organization_id == organization_id, Workflow.is_deleted.is_(False))
            .options(selectinload(Workflow.nodes))
        )
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def list_active(
        self, organization_id: uuid.UUID, *, offset: int = 0, limit: int = 50
    ) -> list[Workflow]:
        stmt = (
            select(Workflow)
            .where(Workflow.organization_id == organization_id, Workflow.is_deleted.is_(False))
            .order_by(Workflow.created_at.desc())
            .offset(offset)
            .limit(limit)
        )
        result = await self.session.execute(stmt)
        return list(result.scalars().all())

