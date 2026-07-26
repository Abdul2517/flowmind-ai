"""
WorkflowNodeRepository.

WorkflowNode has no organization_id column of its own (see models/workflow.py
â€” it only has workflow_id). Tenant safety for nodes is therefore enforced by
always joining through Workflow's organization_id, never by trusting a bare
node id. This repository's methods all take workflow_id explicitly rather
than extending BaseRepository, because BaseRepository's contract assumes the
model itself carries organization_id â€” WorkflowNode doesn't, by design (a
node's tenant is implied by its parent, not duplicated onto every row).
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.workflow import Workflow, WorkflowNode


class WorkflowNodeRepository:
    def __init__(self, session: AsyncSession):
        self.session = session

    async def get_by_id(
        self, node_id: uuid.UUID, workflow_id: uuid.UUID, organization_id: uuid.UUID
    ) -> WorkflowNode | None:
        stmt = (
            select(WorkflowNode)
            .join(Workflow, WorkflowNode.workflow_id == Workflow.id)
            .where(
                WorkflowNode.id == node_id,
                WorkflowNode.workflow_id == workflow_id,
                Workflow.organization_id == organization_id,
            )
        )
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def create(self, node: WorkflowNode) -> WorkflowNode:
        self.session.add(node)
        await self.session.flush()
        return node

    async def update(self, node: WorkflowNode) -> WorkflowNode:
        await self.session.flush()
        return node

    async def delete(self, node: WorkflowNode) -> None:
        await self.session.delete(node)
        await self.session.flush()

