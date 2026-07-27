"""
Execution endpoints.

POST .../execute is deliberately synchronous-looking from the client's
perspective but asynchronous under the hood: it creates a PENDING
WorkflowExecution row, dispatches the Celery task, and returns immediately
with status 202 â€” the client polls GET .../executions/{id} (or a future
websocket/SSE channel) to watch it progress, rather than the HTTP request
blocking for however long the workflow takes to run. Blocking an HTTP
worker for a potentially multi-minute AI pipeline would be a real
scalability mistake, not just a style choice.
"""

import uuid

from fastapi import APIRouter, Depends, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_role
from app.core.database import get_db
from app.core.exceptions import NotFoundError
from app.models.execution import ExecutionTrigger, WorkflowExecution
from app.models.user import User, UserRole
from app.repositories.execution import ExecutionLogRepository, WorkflowExecutionRepository
from app.repositories.workflow import WorkflowRepository
from app.schemas.execution import ExecutionDetailResponse, ExecutionResponse, TriggerExecutionRequest
from app.workers.tasks import execute_workflow_task

router = APIRouter(prefix="/workflows/{workflow_id}/executions", tags=["executions"])

# Any role except VIEWER can trigger a run â€” a Viewer can watch execution history
# (list/get below use get_current_user, no role restriction) but shouldn't be able
# to kick off side effects like sending Slack messages or writing invoice records.
_can_execute = require_role(UserRole.ADMIN, UserRole.MANAGER, UserRole.EMPLOYEE)


@router.post("", response_model=ExecutionResponse, status_code=status.HTTP_202_ACCEPTED)
async def trigger_execution(
    workflow_id: uuid.UUID,
    data: TriggerExecutionRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_execute),
) -> WorkflowExecution:
    workflow_repo = WorkflowRepository(db)
    workflow = await workflow_repo.get_by_id(workflow_id, current_user.organization_id)
    if workflow is None:
        raise NotFoundError(f"Workflow '{workflow_id}' not found.")

    execution_repo = WorkflowExecutionRepository(db)
    execution = WorkflowExecution(
        workflow_id=workflow_id,
        organization_id=current_user.organization_id,
        triggered_by=ExecutionTrigger.MANUAL,
    )
    await execution_repo.create(execution)
    await db.flush()  # populate execution.id before it's embedded in the dispatched task

    task = execute_workflow_task.delay(str(execution.id), data.trigger_payload)
    execution.task_id = task.id
    await execution_repo.update(execution)
    await db.commit()
    return execution


@router.get("", response_model=list[ExecutionResponse])
async def list_executions(
    workflow_id: uuid.UUID,
    offset: int = 0,
    limit: int = 50,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> list[WorkflowExecution]:
    execution_repo = WorkflowExecutionRepository(db)
    return await execution_repo.list_for_workflow(
        workflow_id, current_user.organization_id, offset=offset, limit=limit
    )


@router.get("/{execution_id}", response_model=ExecutionDetailResponse)
async def get_execution(
    workflow_id: uuid.UUID,
    execution_id: uuid.UUID,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> WorkflowExecution:
    execution_repo = WorkflowExecutionRepository(db)
    execution = await execution_repo.get_by_id_with_logs(execution_id, current_user.organization_id)
    if execution is None or execution.workflow_id != workflow_id:
        raise NotFoundError(f"Execution '{execution_id}' not found.")
    return execution

