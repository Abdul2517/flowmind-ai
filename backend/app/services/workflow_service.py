"""
WorkflowService â€” business logic for workflows and their nodes.

The template-cloning logic here is the concrete payoff of the "workflow-as-
data" schema decision from Phase 2: cloning a template is just reading its
default_nodes JSON and writing WorkflowNode rows â€” no template-specific code
path, no special-casing per template. Adding the 7 future templates
(Lead Generation, Email Assistant, etc.) means inserting new Template rows
with their own default_nodes shape; this method does not change.
"""

import uuid

from app.core.exceptions import NotFoundError
from app.models.user import User
from app.models.workflow import Workflow, WorkflowNode
from app.repositories.template import TemplateRepository
from app.repositories.workflow import WorkflowRepository
from app.repositories.workflow_node import WorkflowNodeRepository
from app.schemas.workflow import WorkflowCreate, WorkflowNodeCreate, WorkflowNodeUpdate, WorkflowUpdate


class WorkflowService:
    def __init__(
        self,
        workflow_repo: WorkflowRepository,
        node_repo: WorkflowNodeRepository,
        template_repo: TemplateRepository,
    ):
        self.workflow_repo = workflow_repo
        self.node_repo = node_repo
        self.template_repo = template_repo

    async def create_workflow(self, data: WorkflowCreate, current_user: User) -> Workflow:
        # Check the template first. Inserting an unknown template_id would fail as a
        # database error instead of a clear "not found" response.
        template = None
        if data.template_id is not None:
            template = await self.template_repo.get_by_id(data.template_id)
            if template is None or not template.is_active:
                raise NotFoundError(f"Template '{data.template_id}' not found.")

        workflow = Workflow(
            organization_id=current_user.organization_id,
            created_by_id=current_user.id,
            template_id=data.template_id,
            name=data.name,
            description=data.description,
        )
        await self.workflow_repo.create(workflow)

        if template is not None:
            for node_def in template.default_nodes:
                node = WorkflowNode(
                    workflow_id=workflow.id,
                    node_type=node_def["node_type"],
                    label=node_def["label"],
                    order_index=node_def["order_index"],
                    position_x=node_def.get("position_x", 0),
                    position_y=node_def.get("position_y", 0),
                    config=node_def.get("config", {}),
                )
                await self.node_repo.create(node)

        # Re-fetch with nodes eagerly loaded so the response includes them
        # in one consistent shape, whether cloned from a template or empty.
        return await self.workflow_repo.get_by_id_with_nodes(workflow.id, current_user.organization_id)

    async def get_workflow(self, workflow_id: uuid.UUID, organization_id: uuid.UUID) -> Workflow:
        workflow = await self.workflow_repo.get_by_id_with_nodes(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")
        return workflow

    async def list_workflows(
        self, organization_id: uuid.UUID, *, offset: int = 0, limit: int = 50
    ) -> list[Workflow]:
        return await self.workflow_repo.list_active(organization_id, offset=offset, limit=limit)

    async def update_workflow(
        self, workflow_id: uuid.UUID, data: WorkflowUpdate, organization_id: uuid.UUID
    ) -> Workflow:
        workflow = await self.workflow_repo.get_by_id(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")

        if data.name is not None:
            workflow.name = data.name
        if data.description is not None:
            workflow.description = data.description
        if data.status is not None:
            workflow.status = data.status

        await self.workflow_repo.update(workflow)
        return await self.workflow_repo.get_by_id_with_nodes(workflow_id, organization_id)

    async def delete_workflow(self, workflow_id: uuid.UUID, organization_id: uuid.UUID) -> None:
        """Soft delete â€” see models/workflow.py docstring for why we never hard-delete."""
        workflow = await self.workflow_repo.get_by_id(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")
        workflow.is_deleted = True
        await self.workflow_repo.update(workflow)

    async def add_node(
        self, workflow_id: uuid.UUID, data: WorkflowNodeCreate, organization_id: uuid.UUID
    ) -> WorkflowNode:
        workflow = await self.workflow_repo.get_by_id(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")

        node = WorkflowNode(
            workflow_id=workflow_id,
            node_type=data.node_type,
            label=data.label,
            order_index=data.order_index,
            position_x=data.position_x,
            position_y=data.position_y,
            config=data.config,
        )
        return await self.node_repo.create(node)

    async def update_node(
        self, workflow_id: uuid.UUID, node_id: uuid.UUID, data: WorkflowNodeUpdate, organization_id: uuid.UUID
    ) -> WorkflowNode:
        node = await self.node_repo.get_by_id(node_id, workflow_id, organization_id)
        if node is None:
            raise NotFoundError(f"Node '{node_id}' not found in workflow '{workflow_id}'.")

        if data.label is not None:
            node.label = data.label
        if data.order_index is not None:
            node.order_index = data.order_index
        if data.position_x is not None:
            node.position_x = data.position_x
        if data.position_y is not None:
            node.position_y = data.position_y
        if data.config is not None:
            node.config = data.config

        return await self.node_repo.update(node)

    async def delete_node(self, workflow_id: uuid.UUID, node_id: uuid.UUID, organization_id: uuid.UUID) -> None:
        node = await self.node_repo.get_by_id(node_id, workflow_id, organization_id)
        if node is None:
            raise NotFoundError(f"Node '{node_id}' not found in workflow '{workflow_id}'.")
        await self.node_repo.delete(node)

