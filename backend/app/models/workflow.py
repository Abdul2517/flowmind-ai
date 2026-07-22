"""
Workflow and WorkflowNode models.

Design decision: workflows are stored as data (a graph of nodes + a JSONB
config per node), not as code. A naive implementation would let each workflow
be a Python function or a hardcoded pipeline class per template. That breaks
the moment a non-engineer needs to add a fourth node to "Invoice processing"
from the UI — you'd be shipping a code change for a config change.

Instead: `Workflow` is a named container: `WorkflowNode` rows are its steps,
each with a `node_type`, an `order_index` (or, once the visual builder needs
branching, a `next_node_ids` list), and a `config` JSONB blob whose shape
depends on node_type. The Celery worker (Phase 5) walks this graph generically
— it has one execution engine, not one per template.

Why JSONB for node config instead of a fully normalized config table:
  - Every node_type has a different config shape (an AI node needs a prompt +
    model; a Slack node needs a channel + message template). Normalizing that
    into columns means either a wide sparse table or a table-per-node-type —
    both fight the "add templates without schema changes" goal.
  - JSONB in Postgres is indexable (GIN) and queryable, so we are not giving
    up query power, just column-level type enforcement. Pydantic schemas
    (Phase 3) enforce the shape at the API boundary instead.
  - Trade-off accepted: the database cannot enforce "an ai_prompt node must
    have a `model` field" the way a NOT NULL column would. We accept this
    because the alternative (schema migration per new node type) defeats the
    stated goal of extending templates without touching core system code.

Interview framing: "We chose a config-driven workflow engine over a
compiled/hardcoded pipeline because the product requirement was that ops
teams — not engineers — add and edit automations. That's the same trade-off
tools like Zapier, n8n, and Temporal make: workflow-as-data over
workflow-as-code, accepting weaker DB-level validation for structural
flexibility, and pushing validation to the application layer instead."
"""

import enum
import uuid

from sqlalchemy import Boolean, Enum as SAEnum, ForeignKey, Integer, String, Text
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.models.base import TimestampMixin, UUIDMixin


class WorkflowStatus(str, enum.Enum):
    DRAFT = "draft"
    ACTIVE = "active"
    PAUSED = "paused"
    ARCHIVED = "archived"


class NodeType(str, enum.Enum):
    # Triggers
    TRIGGER_MANUAL = "trigger_manual"
    TRIGGER_EMAIL = "trigger_email"
    TRIGGER_SCHEDULE = "trigger_schedule"
    TRIGGER_WEBHOOK = "trigger_webhook"
    # AI processing
    AI_PROMPT = "ai_prompt"
    AI_DOCUMENT_OCR = "ai_document_ocr"
    AI_RAG_LOOKUP = "ai_rag_lookup"
    # Logic
    CONDITION = "condition"
    DELAY = "delay"
    # Integrations / actions
    HTTP_REQUEST = "http_request"
    SLACK_MESSAGE = "slack_message"
    GOOGLE_SHEETS_APPEND = "google_sheets_append"
    DATABASE_WRITE = "database_write"
    EMAIL_SEND = "email_send"


class Workflow(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "workflows"

    organization_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("organizations.id", ondelete="CASCADE"), nullable=False, index=True
    )
    created_by_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    template_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("templates.id", ondelete="SET NULL"), nullable=True, index=True
    )

    name: Mapped[str] = mapped_column(String(255), nullable=False)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    status: Mapped[WorkflowStatus] = mapped_column(
        SAEnum(WorkflowStatus), default=WorkflowStatus.DRAFT, nullable=False, index=True
    )
    is_deleted: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)  # soft delete, see repositories/base.py

    organization: Mapped["Organization"] = relationship(back_populates="workflows")
    nodes: Mapped[list["WorkflowNode"]] = relationship(
        back_populates="workflow", cascade="all, delete-orphan", order_by="WorkflowNode.order_index"
    )
    executions: Mapped[list["WorkflowExecution"]] = relationship(
        back_populates="workflow", cascade="all, delete-orphan"
    )


class WorkflowNode(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "workflow_nodes"

    workflow_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("workflows.id", ondelete="CASCADE"), nullable=False, index=True
    )
    node_type: Mapped[NodeType] = mapped_column(SAEnum(NodeType), nullable=False)
    label: Mapped[str] = mapped_column(String(255), nullable=False)

    # Execution order within the workflow. Sufficient for the linear/branching-on-condition
    # model used by the three flagship templates. A future visual builder with arbitrary
    # branching would add `next_node_ids: Mapped[list[str]]` (JSONB array) alongside this —
    # additive, not a breaking change to this table.
    order_index: Mapped[int] = mapped_column(Integer, nullable=False)

    # Canvas position, purely for the visual builder — never read by the execution engine.
    position_x: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    position_y: Mapped[int] = mapped_column(Integer, default=0, nullable=False)

    config: Mapped[dict] = mapped_column(JSONB, nullable=False, default=dict)

    workflow: Mapped["Workflow"] = relationship(back_populates="nodes")
