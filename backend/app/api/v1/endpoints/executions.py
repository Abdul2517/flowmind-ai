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

import json
import logging
import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Query, status
from fastapi.concurrency import run_in_threadpool
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_role
from app.core.config import Settings, get_settings
from app.core.database import get_db, get_db_context
from app.core.exceptions import NotFoundError, RateLimitError, ValidationError
from app.models.execution import ExecutionTrigger, WorkflowExecution
from app.models.user import User, UserRole
from app.repositories.execution import ExecutionLogRepository, WorkflowExecutionRepository
from app.repositories.workflow import WorkflowRepository
from app.schemas.execution import ExecutionDetailResponse, ExecutionResponse, TriggerExecutionRequest
from app.services.execution.runner import mark_failed, run_execution
from app.workers.tasks import execute_workflow_task

logger = logging.getLogger(__name__)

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
    settings: Settings = Depends(get_settings),
) -> WorkflowExecution:
    _check_payload(data.trigger_payload, settings.MAX_TRIGGER_PAYLOAD_BYTES)

    workflow_repo = WorkflowRepository(db)
    workflow = await workflow_repo.get_by_id_with_nodes(workflow_id, current_user.organization_id)
    if workflow is None:
        raise NotFoundError(f"Workflow '{workflow_id}' not found.")
    if not workflow.nodes:
        raise ValidationError("Add at least one step before running this workflow.")

    execution_repo = WorkflowExecutionRepository(db)
    await _check_daily_limits(execution_repo, current_user.organization_id, settings)

    execution = WorkflowExecution(
        id=uuid.uuid4(),
        workflow_id=workflow_id,
        organization_id=current_user.organization_id,
        triggered_by=ExecutionTrigger.MANUAL,
    )
    if settings.EXECUTION_MODE == "celery":
        execution.task_id = str(uuid.uuid4())
    await execution_repo.create(execution)
    # Commit before starting the run. Otherwise a fast worker can look for a row it
    # can't see yet, and the run stays PENDING forever. This also releases the
    # daily-limit lock before the run starts.
    await db.commit()

    if settings.EXECUTION_MODE == "inline":
        async with get_db_context() as run_session:
            await run_execution(run_session, execution.id, data.trigger_payload, settings)
    else:
        try:
            # Publishing is a blocking network call, so keep it off the event loop.
            await run_in_threadpool(
                execute_workflow_task.apply_async,
                args=[str(execution.id), data.trigger_payload],
                task_id=execution.task_id,
                retry=False,
            )
        except Exception:
            logger.exception("Could not queue execution %s", execution.id)
            await mark_failed(db, execution.id, "The run couldn't be queued. Try again later.")

    await db.refresh(execution)
    return execution


def _check_payload(payload: dict, max_bytes: int) -> None:
    if any(key.startswith("_") for key in payload):
        raise ValidationError("Input names can't start with an underscore.")
    if len(json.dumps(payload, ensure_ascii=False).encode("utf-8")) > max_bytes:
        raise ValidationError(f"The input is too large. The limit is {max_bytes} bytes.")


async def _check_daily_limits(
    repo: WorkflowExecutionRepository, organization_id: uuid.UUID, settings: Settings
) -> None:
    """Limit AI costs. Failed runs count too, because they may have used the AI provider."""
    await repo.lock_daily_limit()
    today = datetime.now(timezone.utc).replace(hour=0, minute=0, second=0, microsecond=0)
    if await repo.count_since(today, organization_id) >= settings.MAX_RUNS_PER_ORG_PER_DAY:
        raise RateLimitError("Your workspace has reached its daily run limit. Try again tomorrow (UTC).")
    if await repo.count_since(today) >= settings.MAX_RUNS_TOTAL_PER_DAY:
        raise RateLimitError("The service has reached its daily run limit. Try again tomorrow (UTC).")


@router.get("", response_model=list[ExecutionResponse])
async def list_executions(
    workflow_id: uuid.UUID,
    offset: int = Query(default=0, ge=0),
    limit: int = Query(default=50, ge=1, le=100),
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

