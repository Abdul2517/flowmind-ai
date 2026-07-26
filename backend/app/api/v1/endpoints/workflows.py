"""
Workflow endpoints â€” the first routes in the codebase that actually gate
by role. Read routes (list/get) accept any authenticated user; write routes
(create/update/delete, node management) require ADMIN or MANAGER via
`require_role`. This is deliberate: a VIEWER or EMPLOYEE should be able to
see a workflow their team built without being able to change it.
"""

import uuid

from fastapi import APIRouter, Depends, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_role
from app.core.database import get_db
from app.models.user import User, UserRole
from app.models.workflow import Workflow, WorkflowNode
from app.repositories.template import TemplateRepository
from app.repositories.workflow import WorkflowRepository
from app.repositories.workflow_node import WorkflowNodeRepository
from app.schemas.workflow import (
    WorkflowCreate,
    WorkflowListItem,
    WorkflowNodeCreate,
    WorkflowNodeResponse,
    WorkflowNodeUpdate,
    WorkflowResponse,
    WorkflowUpdate,
)
from app.services.workflow_service import WorkflowService

router = APIRouter(prefix="/workflows", tags=["workflows"])

_can_edit = require_role(UserRole.ADMIN, UserRole.MANAGER)


def get_workflow_service(db: AsyncSession = Depends(get_db)) -> WorkflowService:
    return WorkflowService(WorkflowRepository(db), WorkflowNodeRepository(db), TemplateRepository(db))


@router.post("", response_model=WorkflowResponse, status_code=status.HTTP_201_CREATED)
async def create_workflow(
    data: WorkflowCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> Workflow:
    workflow = await service.create_workflow(data, current_user)
    await db.commit()
    return workflow


@router.get("", response_model=list[WorkflowListItem])
async def list_workflows(
    offset: int = 0,
    limit: int = 50,
    current_user: User = Depends(get_current_user),
    service: WorkflowService = Depends(get_workflow_service),
) -> list[Workflow]:
    return await service.list_workflows(current_user.organization_id, offset=offset, limit=limit)


@router.get("/{workflow_id}", response_model=WorkflowResponse)
async def get_workflow(
    workflow_id: uuid.UUID,
    current_user: User = Depends(get_current_user),
    service: WorkflowService = Depends(get_workflow_service),
) -> Workflow:
    return await service.get_workflow(workflow_id, current_user.organization_id)


@router.patch("/{workflow_id}", response_model=WorkflowResponse)
async def update_workflow(
    workflow_id: uuid.UUID,
    data: WorkflowUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> Workflow:
    workflow = await service.update_workflow(workflow_id, data, current_user.organization_id)
    await db.commit()
    return workflow


@router.delete("/{workflow_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_workflow(
    workflow_id: uuid.UUID,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(require_role(UserRole.ADMIN)),  # only admins can delete, not managers
    service: WorkflowService = Depends(get_workflow_service),
) -> None:
    await service.delete_workflow(workflow_id, current_user.organization_id)
    await db.commit()


@router.post("/{workflow_id}/nodes", response_model=WorkflowNodeResponse, status_code=status.HTTP_201_CREATED)
async def add_node(
    workflow_id: uuid.UUID,
    data: WorkflowNodeCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> WorkflowNode:
    node = await service.add_node(workflow_id, data, current_user.organization_id)
    await db.commit()
    return node


@router.patch("/{workflow_id}/nodes/{node_id}", response_model=WorkflowNodeResponse)
async def update_node(
    workflow_id: uuid.UUID,
    node_id: uuid.UUID,
    data: WorkflowNodeUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> WorkflowNode:
    node = await service.update_node(workflow_id, node_id, data, current_user.organization_id)
    await db.commit()
    return node


@router.delete("/{workflow_id}/nodes/{node_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_node(
    workflow_id: uuid.UUID,
    node_id: uuid.UUID,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> None:
    await service.delete_node(workflow_id, node_id, current_user.organization_id)
    await db.commit()

