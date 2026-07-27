"""
Model registry.

Why this file exists: Alembic's `--autogenerate` diffs Base.metadata against
the live database. If a model module is never imported anywhere, SQLAlchemy
never registers its table on Base.metadata, and autogenerate silently omits
it â€” producing a migration that looks correct but is missing a table. This
module is the single place that imports every model, and Alembic's env.py
imports only this file. Adding a new model without adding it here is a
review-time catch (grep this file), not a runtime mystery.
"""

from app.core.database import Base  # noqa: F401
from app.models.contact import ContactInquiry  # noqa: F401
from app.models.execution import ExecutionLog, WorkflowExecution  # noqa: F401
from app.models.platform import AIConversation, ApiKey, Notification, Template  # noqa: F401
from app.models.user import Organization, User  # noqa: F401
from app.models.workflow import Workflow, WorkflowNode  # noqa: F401
from app.models.workflow_record import WorkflowRecord  # noqa: F401

__all__ = [
    "Base",
    "Organization",
    "User",
    "Workflow",
    "WorkflowNode",
    "WorkflowExecution",
    "ExecutionLog",
    "WorkflowRecord",
    "Template",
    "ApiKey",
    "AIConversation",
    "Notification",
    "ContactInquiry",
]

