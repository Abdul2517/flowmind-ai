"""
WorkflowRecord â€” the real, honest target for `database_write` nodes today.

Design decision: this is deliberately NOT a fake implementation. The three
flagship templates' `database_write` nodes name a logical target
("invoices", "candidates") that doesn't have a purpose-built table yet â€”
those come with the domain-specific template features in a later phase
(e.g. a real Invoice model with amount/vendor/due_date columns). Until then,
this table is the genuine, queryable, permanent persistence layer a
database_write node writes to â€” `target_table` records what the node
*intended* to write to, `payload` holds the actual data.

This is the same "workflow-as-data" trade-off as WorkflowNode.config: we
accept a JSONB sink now, with a clear upgrade path (add a real Invoice
model + repository, then update the database_write executor to write
there instead) rather than block the execution engine on tables that are
out of scope for this phase.
"""

import uuid

from sqlalchemy import ForeignKey, String
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.core.database import Base
from app.models.base import TimestampMixin, UUIDMixin


class WorkflowRecord(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "workflow_records"

    organization_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("organizations.id", ondelete="CASCADE"), nullable=False, index=True
    )
    workflow_execution_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("workflow_executions.id", ondelete="CASCADE"), nullable=False, index=True
    )
    target_table: Mapped[str] = mapped_column(String(100), nullable=False, index=True)
    payload: Mapped[dict] = mapped_column(JSONB, nullable=False, default=dict)

