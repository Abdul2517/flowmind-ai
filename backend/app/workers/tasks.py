"""
Celery task entrypoint for running a workflow execution.

Bridges Celery's sync task model onto the async engine via asyncio.run,
using get_task_db_context (app/core/database.py) â€” NOT the shared app
engine â€” because a fresh event loop per task invocation cannot safely
reuse a connection pool built on a different loop. See that function's
docstring for the full reasoning; this is a real bug class in async
SQLAlchemy + Celery, not a hypothetical one.
"""

import asyncio
import uuid

from app.core.config import get_settings
from app.core.database import get_task_db_context
from app.repositories.execution import ExecutionLogRepository, WorkflowExecutionRepository
from app.repositories.workflow import WorkflowRepository
from app.services.execution.engine import WorkflowExecutionEngine
from app.workers.celery_app import celery_app


@celery_app.task(name="execute_workflow", bind=True)
def execute_workflow_task(self, execution_id: str, trigger_payload: dict | None = None) -> str:
    asyncio.run(_run(execution_id, trigger_payload))
    return execution_id


async def _run(execution_id: str, trigger_payload: dict | None) -> None:
    settings = get_settings()
    async with get_task_db_context() as session:
        engine = WorkflowExecutionEngine(
            session=session,
            workflow_repo=WorkflowRepository(session),
            execution_repo=WorkflowExecutionRepository(session),
            log_repo=ExecutionLogRepository(session),
            settings=settings,
        )
        await engine.run(uuid.UUID(execution_id), trigger_payload=trigger_payload)

