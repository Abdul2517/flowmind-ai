"""
Template, ApiKey, AIConversation, and Notification models.

Template: the catalog entry behind "Templates" page / "Use template" button.
Cloning a template means copying its `default_nodes` JSONB into a new
Workflow's WorkflowNode rows — templates are never executed directly, they're
blueprints. This keeps "add a new template" a data-insert operation (matches
the scalability requirement to add 7 more templates later without touching
the execution engine).

ApiKey: hashed-at-rest platform API keys for programmatic access (future
public API), separate from AI provider keys. We store a bcrypt hash + a
non-secret prefix (e.g. `fm_live_8f2a...`) for display in the UI, following
the same pattern Stripe/GitHub use — the full key is shown exactly once at
creation and never again.

AIConversation: persists RAG/chat history for the Customer Support Agent
template specifically, but modeled generically (workflow_execution_id link)
so any future conversational node can reuse it rather than each template
inventing its own chat-log table.

Notification: in-app notification feed shown in the dashboard bell icon —
distinct from the transactional emails in the Contact System (Phase 6),
which are one-off sends, not a persisted feed a user reads later.
"""

import enum
import uuid
from datetime import datetime

from sqlalchemy import Boolean, Enum as SAEnum, ForeignKey, String, Text
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.models.base import TimestampMixin, UUIDMixin


class TemplateCategory(str, enum.Enum):
    DOCUMENT_AI = "document_ai"
    CUSTOMER_SUPPORT = "customer_support"
    HR_RECRUITING = "hr_recruiting"
    SALES_CRM = "sales_crm"
    PRODUCTIVITY = "productivity"


class Template(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "templates"

    slug: Mapped[str] = mapped_column(String(100), unique=True, nullable=False, index=True)
    name: Mapped[str] = mapped_column(String(255), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    category: Mapped[TemplateCategory] = mapped_column(SAEnum(TemplateCategory), nullable=False, index=True)
    icon: Mapped[str] = mapped_column(String(50), default="workflow", nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    # Blueprint copied into WorkflowNode rows when a user clicks "Use template".
    default_nodes: Mapped[list[dict]] = mapped_column(JSONB, nullable=False, default=list)

    # Intentionally no reverse `workflows` relationship here. Workflow -> Template is a
    # one-directional FK (template_id, declared in workflow.py) used only to attribute a
    # workflow's origin. A reverse collection would force-load an unbounded list of every
    # workflow ever cloned from a popular template, for no query this product needs — if
    # that need appears later (e.g. "template usage analytics"), it belongs in a paginated
    # repository query (`WorkflowRepository.list_by_template`), not an ORM relationship.


class ApiKeyScope(str, enum.Enum):
    READ_ONLY = "read_only"
    FULL_ACCESS = "full_access"


class ApiKey(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "api_keys"

    organization_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("organizations.id", ondelete="CASCADE"), nullable=False, index=True
    )
    created_by_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    name: Mapped[str] = mapped_column(String(255), nullable=False)
    key_prefix: Mapped[str] = mapped_column(String(20), nullable=False)  # e.g. "fm_live_8f2a" — safe to display
    hashed_key: Mapped[str] = mapped_column(String(255), nullable=False)  # bcrypt hash of the full key
    scope: Mapped[ApiKeyScope] = mapped_column(SAEnum(ApiKeyScope), default=ApiKeyScope.READ_ONLY, nullable=False)
    last_used_at: Mapped[datetime | None] = mapped_column(nullable=True)
    is_revoked: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)


class AIConversation(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "ai_conversations"

    organization_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("organizations.id", ondelete="CASCADE"), nullable=False, index=True
    )
    workflow_execution_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("workflow_executions.id", ondelete="SET NULL"), nullable=True, index=True
    )
    channel: Mapped[str] = mapped_column(String(50), nullable=False)  # "email" | "chat" | "slack"
    external_thread_id: Mapped[str | None] = mapped_column(String(255), nullable=True, index=True)

    # Ordered list of {role, content, timestamp} — a conversation transcript.
    # JSONB here for the same reason as workflow node config: message shape
    # varies slightly per channel (Slack has thread_ts, email has message-id),
    # and this table is written-once-per-turn, read-whole, never queried by
    # message content — a normalized messages table would add join cost with
    # no corresponding query benefit for this access pattern.
    messages: Mapped[list[dict]] = mapped_column(JSONB, nullable=False, default=list)
    was_escalated: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)


class NotificationType(str, enum.Enum):
    EXECUTION_FAILED = "execution_failed"
    EXECUTION_SUCCESS = "execution_success"
    WORKFLOW_PAUSED = "workflow_paused"
    SYSTEM = "system"


class Notification(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "notifications"

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    type: Mapped[NotificationType] = mapped_column(SAEnum(NotificationType), nullable=False)
    title: Mapped[str] = mapped_column(String(255), nullable=False)
    message: Mapped[str] = mapped_column(Text, nullable=False)
    is_read: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False, index=True)
    link: Mapped[str | None] = mapped_column(String(500), nullable=True)
