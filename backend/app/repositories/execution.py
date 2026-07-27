"""
WorkflowExecutionRepository and ExecutionLogRepository.

get_by_id_raw exists alongside BaseRepository's get_by_id because the
Celery task (workers/tasks.py) only has an execution_id, not the caller's
organization_id â€” it resolves the organization from the execution row
itself. This is safe specifically because the execution_id is a UUID
generated server-side when the execution was created (never client-
suppliable in a way that lets one org guess another's execution ids), and
the id was already validated against the tenant at creation time in the
API layer. Everywhere in the API layer, the normal tenant-scoped get_by_id
is used instead â€” this raw variant is intentionally confined to the
worker's internal resolution step.
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.models.execution import ExecutionLog, WorkflowExecution
from app.repositories.base import BaseRepository


class WorkflowExecutionRepository(BaseRepository[WorkflowExecution]):
    def __init__(self, session: AsyncSession):
        super().__init__(WorkflowExecution, session)

    async def get_by_id_raw(self, id: uuid.UUID) -> WorkflowExecution | None:
        stmt = select(WorkflowExecution).where(WorkflowExecution.id == id)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def get_by_id_with_logs(
        self, id: uuid.UUID, organization_id: uuid.UUID
    ) -> WorkflowExecution | None:
        stmt = (
            select(WorkflowExecution)
            .where(WorkflowExecution.id == id, WorkflowExecution.organization_id == organization_id)
            .options(selectinload(WorkflowExecution.logs))
        )
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def list_for_workflow(
        self, workflow_id: uuid.UUID, organization_id: uuid.UUID, *, offset: int = 0, limit: int = 50
    ) -> list[WorkflowExecution]:
        stmt = (
            select(WorkflowExecution)
            .where(
                WorkflowExecution.workflow_id == workflow_id,
                WorkflowExecution.organization_id == organization_id,
            )
            .order_by(WorkflowExecution.created_at.desc())
            .offset(offset)
            .limit(limit)
        )
        result = await self.session.execute(stmt)
        return list(result.scalars().all())


class ExecutionLogRepository:
    def __init__(self, session: AsyncSession):
        self.session = session

    async def create(self, log: ExecutionLog) -> ExecutionLog:
        self.session.add(log)
        await self.session.flush()
        return log

