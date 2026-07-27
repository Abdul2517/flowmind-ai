"""
WorkflowExecution and ExecutionLog models.

Design decision: separate "execution" (one row per workflow run) from
"execution log" (many rows per run, one per node step) instead of a single
wide table.

Why: the dashboard's "recent executions" table needs one row per run with
aggregate status/duration â€” that's a cheap, small, frequently-polled query.
The builder's execution console needs the full step-by-step trace for one
specific run â€” that's a rarer, heavier query. Splitting them means the hot
path (list view) never scans log-line-level data it doesn't need.

This is also the concrete implementation of the "full audit trail for
compliance" requirement from the brief: every ExecutionLog row captures
node_type, input, output, and duration, so an enterprise customer's
compliance team can reconstruct exactly what an AI node read and decided,
not just that "the workflow succeeded."

Trade-off: two tables means every execution write is at minimum a 1+N insert
(1 execution row, N log rows). We accept this because compliance/debuggability
is a stated product requirement, not a nice-to-have â€” this is exactly the
kind of feature that's expensive to retrofit if the schema didn't support it
from day one.
"""

import enum
import uuid
from datetime import datetime

from sqlalchemy import DateTime, Enum as SAEnum, Float, ForeignKey, Integer, String, Text
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.models.base import TimestampMixin, UUIDMixin


class ExecutionStatus(str, enum.Enum):
    PENDING = "pending"
    RUNNING = "running"
    SUCCESS = "success"
    FAILED = "failed"
    CANCELLED = "cancelled"


class ExecutionTrigger(str, enum.Enum):
    MANUAL = "manual"
    SCHEDULE = "schedule"
    WEBHOOK = "webhook"
    EMAIL = "email"


class WorkflowExecution(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "workflow_executions"

    workflow_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("workflows.id", ondelete="CASCADE"), nullable=False, index=True
    )
    organization_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("organizations.id", ondelete="CASCADE"), nullable=False, index=True
    )
    triggered_by: Mapped[ExecutionTrigger] = mapped_column(SAEnum(ExecutionTrigger), nullable=False)
    status: Mapped[ExecutionStatus] = mapped_column(
        SAEnum(ExecutionStatus), default=ExecutionStatus.PENDING, nullable=False, index=True
    )

    # Explicit DateTime(timezone=True) matters here: without it, SQLAlchemy/asyncpg
    # creates a naive TIMESTAMP column, but the execution engine writes
    # datetime.now(timezone.utc) â€” an aware datetime. Mixing naive columns with
    # aware Python values raises a DataError at write time, not at migration time,
    # which is why this only surfaces once something actually writes to these
    # columns rather than at schema-review time.
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    duration_ms: Mapped[int | None] = mapped_column(Integer, nullable=True)

    error_message: Mapped[str | None] = mapped_column(Text, nullable=True)

    # Celery task id â€” lets the API poll/cancel the underlying async task without
    # coupling the DB row to Celery internals beyond this one string reference.
    task_id: Mapped[str | None] = mapped_column(String(255), nullable=True, index=True)

    workflow: Mapped["Workflow"] = relationship(back_populates="executions")
    logs: Mapped[list["ExecutionLog"]] = relationship(
        back_populates="execution", cascade="all, delete-orphan", order_by="ExecutionLog.created_at"
    )


class ExecutionLog(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "execution_logs"

    execution_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("workflow_executions.id", ondelete="CASCADE"), nullable=False, index=True
    )
    node_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("workflow_nodes.id", ondelete="SET NULL"), nullable=True
    )
    node_type: Mapped[str] = mapped_column(String(100), nullable=False)  # denormalized: survives node deletion
    status: Mapped[ExecutionStatus] = mapped_column(SAEnum(ExecutionStatus), nullable=False)

    input_data: Mapped[dict | None] = mapped_column(JSONB, nullable=True)
    output_data: Mapped[dict | None] = mapped_column(JSONB, nullable=True)
    error_message: Mapped[str | None] = mapped_column(Text, nullable=True)

    duration_ms: Mapped[int | None] = mapped_column(Integer, nullable=True)
    ai_tokens_used: Mapped[int | None] = mapped_column(Integer, nullable=True)  # for AI nodes: cost/usage tracking
    ai_cost_usd: Mapped[float | None] = mapped_column(Float, nullable=True)

    execution: Mapped["WorkflowExecution"] = relationship(back_populates="logs")

