"""Runs one execution. Shared by the Celery task and inline mode."""

import logging
import uuid
from datetime import datetime, timezone

from sqlalchemy import update
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.models.execution import ExecutionStatus, WorkflowExecution
from app.repositories.execution import ExecutionLogRepository, WorkflowExecutionRepository
from app.repositories.workflow import WorkflowRepository
from app.services.execution.engine import WorkflowExecutionEngine

logger = logging.getLogger(__name__)


async def run_execution(
    session: AsyncSession, execution_id: uuid.UUID, trigger_payload: dict | None, settings: Settings
) -> None:
    engine = WorkflowExecutionEngine(
        session=session,
        workflow_repo=WorkflowRepository(session),
        execution_repo=WorkflowExecutionRepository(session),
        log_repo=ExecutionLogRepository(session),
        settings=settings,
    )
    try:
        await engine.run(execution_id, trigger_payload=trigger_payload)
    except Exception:
        # Last resort, for example when the database rejects a write mid-run.
        logger.exception("Execution %s stopped unexpectedly", execution_id)
        await session.rollback()
        await mark_failed(session, execution_id, "The run stopped because of an unexpected error.")


async def mark_failed(session: AsyncSession, execution_id: uuid.UUID, message: str) -> None:
    """Fail a run unless it has already finished."""
    await session.execute(
        update(WorkflowExecution)
        .where(
            WorkflowExecution.id == execution_id,
            WorkflowExecution.status.in_([ExecutionStatus.PENDING, ExecutionStatus.RUNNING]),
        )
        .values(
            status=ExecutionStatus.FAILED,
            error_message=message,
            completed_at=datetime.now(timezone.utc),
        )
    )
    await session.commit()
