"""
WorkflowExecutionEngine â€” walks a workflow's nodes and runs them.

Current model is strictly linear (nodes run in order_index order). A
condition node evaluating False stops the run rather than branching to an
alternate path â€” the schema doesn't yet store per-node "next node on
false/true" edges (see models/workflow.py: WorkflowNode docstring flags this
as the addition needed for a true visual-builder branching model). Treating
"condition failed" as "run stops, marked SUCCESS with a note" rather than
FAILED is the honest semantic for now: routing an invoice to manual review
because confidence was low is not an error, it's the workflow doing its job.

Every node's result is logged to ExecutionLog before continuing â€” even on
failure, the log for the failing node is written before the exception
propagates, so the audit trail always shows exactly which node failed and
why, not just "the workflow failed."
"""

import logging
import time
import uuid
from datetime import datetime, timezone

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.exceptions import AppError, NotFoundError
from app.models.execution import ExecutionLog, ExecutionStatus, WorkflowExecution
from app.models.workflow_record import WorkflowRecord
from app.repositories.execution import ExecutionLogRepository, WorkflowExecutionRepository
from app.repositories.workflow import WorkflowRepository
from app.services.execution.executors import NODE_EXECUTORS, NodeExecutionContext

logger = logging.getLogger(__name__)


def _public_error(exc: Exception) -> str:
    """Show expected errors to users, but keep internal details in the server logs."""
    if isinstance(exc, (AppError, ValueError)):
        return str(exc)
    logger.error("Unexpected workflow error", exc_info=exc)
    return "This step failed because of an unexpected error."


class WorkflowExecutionEngine:
    def __init__(
        self,
        session: AsyncSession,
        workflow_repo: WorkflowRepository,
        execution_repo: WorkflowExecutionRepository,
        log_repo: ExecutionLogRepository,
        settings: Settings,
    ):
        self.session = session
        self.workflow_repo = workflow_repo
        self.execution_repo = execution_repo
        self.log_repo = log_repo
        self.settings = settings

    async def run(self, execution_id: uuid.UUID, trigger_payload: dict | None = None) -> WorkflowExecution:
        execution = await self.execution_repo.get_by_id_raw(execution_id)
        if execution is None:
            raise NotFoundError(f"Execution '{execution_id}' not found.")

        # Celery can deliver a task more than once (task_acks_late). Claiming the run
        # atomically stops a repeat delivery from sending messages or saving data twice.
        # If a worker crashes after claiming a run, that run stays RUNNING.
        if not await self.execution_repo.claim_pending(execution_id):
            logger.info("Execution %s was already claimed; skipping", execution_id)
            return execution
        await self.session.commit()
        await self.session.refresh(execution)

        workflow = await self.workflow_repo.get_by_id_with_nodes(execution.workflow_id, execution.organization_id)
        if workflow is None:
            execution.status = ExecutionStatus.FAILED
            execution.error_message = "This workflow was deleted before the run started."
            execution.completed_at = datetime.now(timezone.utc)
            await self.session.commit()
            return execution

        # Trigger payload keys are flattened directly into run_context (not just kept
        # nested under _trigger_payload) so the FIRST real node in the pipeline â€”
        # commonly a condition checking a value the trigger itself provided, e.g. a
        # webhook payload's "confidence" field â€” can reference it by name. The nested
        # _trigger_payload copy is kept too, for any executor that wants the raw,
        # un-merged original payload specifically rather than the accumulated context.
        run_context: dict = {"_trigger_payload": trigger_payload or {}, **(trigger_payload or {})}
        run_started = time.monotonic()

        try:
            for node in sorted(workflow.nodes, key=lambda n: n.order_index):
                node_result = await self._execute_node(execution, node, run_context)
                run_context.update({k: v for k, v in node_result.items() if not k.startswith("_")})

                if node_result.get("condition_passed") is False:
                    execution.status = ExecutionStatus.SUCCESS
                    execution.error_message = f"Stopped at '{node.label}': condition not met."
                    break
            else:
                execution.status = ExecutionStatus.SUCCESS

        except Exception as exc:
            execution.status = ExecutionStatus.FAILED
            execution.error_message = _public_error(exc)

        execution.completed_at = datetime.now(timezone.utc)
        execution.duration_ms = int((time.monotonic() - run_started) * 1000)
        await self.execution_repo.update(execution)
        await self.session.commit()
        return execution

    async def _execute_node(self, execution: WorkflowExecution, node, run_context: dict) -> dict:
        node_started = time.monotonic()
        ctx = NodeExecutionContext(
            config=node.config,
            context=dict(run_context),
            settings=self.settings,
            trigger_payload=run_context.get("_trigger_payload", {}),
        )
        executor = NODE_EXECUTORS[node.node_type]

        try:
            result = await executor(ctx)
            duration_ms = int((time.monotonic() - node_started) * 1000)

            if "_database_write_table" in result:
                await self._persist_database_write(execution, result)

            await self.log_repo.create(
                ExecutionLog(
                    execution_id=execution.id,
                    node_id=node.id,
                    node_type=node.node_type.value,
                    status=ExecutionStatus.SUCCESS,
                    input_data=ctx.context,
                    output_data={k: v for k, v in result.items() if not k.startswith("_")},
                    duration_ms=duration_ms,
                )
            )
            await self.session.commit()
            return result

        except Exception as exc:
            duration_ms = int((time.monotonic() - node_started) * 1000)
            await self.log_repo.create(
                ExecutionLog(
                    execution_id=execution.id,
                    node_id=node.id,
                    node_type=node.node_type.value,
                    status=ExecutionStatus.FAILED,
                    input_data=ctx.context,
                    error_message=_public_error(exc),
                    duration_ms=duration_ms,
                )
            )
            await self.session.commit()
            raise

    async def _persist_database_write(self, execution: WorkflowExecution, result: dict) -> None:
        record = WorkflowRecord(
            organization_id=execution.organization_id,
            workflow_execution_id=execution.id,
            target_table=result["_database_write_table"],
            payload=result["_database_write_payload"],
        )
        self.session.add(record)
        await self.session.flush()

