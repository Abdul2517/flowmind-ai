# FlowMind AI - Phase 5 file setup (Celery execution engine)
New-Item -ItemType Directory -Path backend\app\services\execution -Force | Out-Null

$content = @'
"""
Database engine and session management.

Design decision: async SQLAlchemy (asyncpg driver) instead of sync SQLAlchemy.
FastAPI is an ASGI framework built on asyncio; a sync DB driver would block the
event loop on every query unless every call is wrapped in a threadpool (what
FastAPI does automatically for sync-def routes, at a throughput cost). Since this
platform's core value prop is running many concurrent workflow executions and
API calls, async I/O all the way down avoids that ceiling.

Trade-off: async SQLAlchemy has a smaller ecosystem of examples than sync, and
you must be disciplined about not sharing a session across concurrent tasks.
We accept that cost for the throughput headroom.
"""

from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.orm import DeclarativeBase

from app.core.config import get_settings

settings = get_settings()

engine = create_async_engine(
    settings.DATABASE_URI,
    pool_size=settings.DATABASE_POOL_SIZE,
    max_overflow=settings.DATABASE_MAX_OVERFLOW,
    pool_pre_ping=True,  # detects stale connections (e.g. after DB failover) before use
    echo=settings.DEBUG,
)

AsyncSessionLocal = async_sessionmaker(
    bind=engine,
    class_=AsyncSession,
    expire_on_commit=False,  # allows accessing ORM attrs after commit, needed for response serialization
    autoflush=False,
)


class Base(DeclarativeBase):
    """Declarative base for all ORM models. One shared metadata object for Alembic autogenerate."""
    pass


async def get_db() -> AsyncGenerator[AsyncSession, None]:
    """
    FastAPI dependency that yields a request-scoped session and guarantees cleanup.

    One session per request (not per app, not per call) is the standard SQLAlchemy
    unit-of-work pattern: it lets multiple repository calls within a single request
    share one transaction, so a service method that writes to two tables either
    commits both or rolls back both.
    """
    async with AsyncSessionLocal() as session:
        try:
            yield session
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()


@asynccontextmanager
async def get_db_context() -> AsyncGenerator[AsyncSession, None]:
    """Same pattern as get_db, usable outside of FastAPI's DI system — e.g. inside a long-lived
    async process that shares this module's event loop with the rest of the app."""
    async with AsyncSessionLocal() as session:
        try:
            yield session
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()


@asynccontextmanager
async def get_task_db_context() -> AsyncGenerator[AsyncSession, None]:
    """
    Session factory for Celery tasks specifically — NOT the same as get_db_context.

    Why this exists as a separate function: a Celery task calls `asyncio.run(...)`,
    which creates a brand-new event loop every single invocation. The module-level
    `engine` above is a long-lived asyncpg connection pool created once, on whichever
    loop happened to be running at import time. asyncpg connections are bound to the
    event loop they were opened on — reusing that pool from a *different* loop
    (which is exactly what happens on the second, third, Nth task a Celery worker
    processes) raises a real, reproducible "attached to a different loop" error.

    The fix: build a fresh engine (with NullPool — no connections held open between
    calls, since a Celery task is not a high-frequency hot path the way an API
    request is) scoped to this one task invocation, and dispose it before returning.
    This guarantees every connection this engine ever opens is opened and closed on
    the same loop. The small per-task connection-setup cost is the right trade-off
    for correctness here — the alternative (a shared pool that intermittently breaks
    on the Nth task) is a production incident waiting to happen, not a style choice.
    """
    from sqlalchemy.pool import NullPool

    task_engine = create_async_engine(settings.DATABASE_URI, poolclass=NullPool, echo=settings.DEBUG)
    task_session_maker = async_sessionmaker(bind=task_engine, class_=AsyncSession, expire_on_commit=False)

    try:
        async with task_session_maker() as session:
            try:
                yield session
            except Exception:
                await session.rollback()
                raise
            finally:
                await session.close()
    finally:
        await task_engine.dispose()

'@
Set-Content -Path "backend\app\core\database.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\core\database.py"

$content = @'
"""
Application exception hierarchy.

Design decision: services raise these domain exceptions, never HTTPException
directly. HTTPException is a FastAPI/Starlette concept — importing it into
the service layer would couple business logic to the web framework, making
services impossible to reuse from a Celery task or a CLI script (both real
future needs: Celery executes workflows, and a management CLI is a common
ops requirement). A single exception handler in main.py (Phase 3, below)
translates these into the correct HTTP status once, at the boundary.

This is the same reasoning as the Repository Pattern: keep framework
concerns at the edges, keep the middle framework-agnostic.
"""


class AppError(Exception):
    """Base class for all domain-level errors."""


class AuthenticationError(AppError):
    """Invalid credentials, expired/invalid token, etc. Maps to HTTP 401."""


class AuthorizationError(AppError):
    """Authenticated, but not permitted to perform this action. Maps to HTTP 403."""


class NotFoundError(AppError):
    """Requested resource does not exist (or isn't visible to this tenant). Maps to HTTP 404."""


class ConflictError(AppError):
    """Request conflicts with existing state, e.g. duplicate email. Maps to HTTP 409."""


class ValidationError(AppError):
    """Domain-level validation failure not caught by Pydantic. Maps to HTTP 422."""


class ConfigurationError(AppError):
    """
    A node requires external configuration (AI provider key, webhook URL,
    SMTP credentials) that isn't set. Raised instead of silently succeeding
    or fabricating a result — an unconfigured integration is a real failure
    state a workflow author needs to see and fix, not a false positive.
    """

'@
Set-Content -Path "backend\app\core\exceptions.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\core\exceptions.py"

$content = @'
"""
Model registry.

Why this file exists: Alembic's `--autogenerate` diffs Base.metadata against
the live database. If a model module is never imported anywhere, SQLAlchemy
never registers its table on Base.metadata, and autogenerate silently omits
it — producing a migration that looks correct but is missing a table. This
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

'@
Set-Content -Path "backend\app\models\__init__.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\models\__init__.py"

$content = @'
"""
WorkflowExecution and ExecutionLog models.

Design decision: separate "execution" (one row per workflow run) from
"execution log" (many rows per run, one per node step) instead of a single
wide table.

Why: the dashboard's "recent executions" table needs one row per run with
aggregate status/duration — that's a cheap, small, frequently-polled query.
The builder's execution console needs the full step-by-step trace for one
specific run — that's a rarer, heavier query. Splitting them means the hot
path (list view) never scans log-line-level data it doesn't need.

This is also the concrete implementation of the "full audit trail for
compliance" requirement from the brief: every ExecutionLog row captures
node_type, input, output, and duration, so an enterprise customer's
compliance team can reconstruct exactly what an AI node read and decided,
not just that "the workflow succeeded."

Trade-off: two tables means every execution write is at minimum a 1+N insert
(1 execution row, N log rows). We accept this because compliance/debuggability
is a stated product requirement, not a nice-to-have — this is exactly the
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
    # datetime.now(timezone.utc) — an aware datetime. Mixing naive columns with
    # aware Python values raises a DataError at write time, not at migration time,
    # which is why this only surfaces once something actually writes to these
    # columns rather than at schema-review time.
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    duration_ms: Mapped[int | None] = mapped_column(Integer, nullable=True)

    error_message: Mapped[str | None] = mapped_column(Text, nullable=True)

    # Celery task id — lets the API poll/cancel the underlying async task without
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

'@
Set-Content -Path "backend\app\models\execution.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\models\execution.py"

$content = @'
"""
WorkflowRecord — the real, honest target for `database_write` nodes today.

Design decision: this is deliberately NOT a fake implementation. The three
flagship templates' `database_write` nodes name a logical target
("invoices", "candidates") that doesn't have a purpose-built table yet —
those come with the domain-specific template features in a later phase
(e.g. a real Invoice model with amount/vendor/due_date columns). Until then,
this table is the genuine, queryable, permanent persistence layer a
database_write node writes to — `target_table` records what the node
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

'@
Set-Content -Path "backend\app\models\workflow_record.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\models\workflow_record.py"

$content = @'
"""
WorkflowExecutionRepository and ExecutionLogRepository.

get_by_id_raw exists alongside BaseRepository's get_by_id because the
Celery task (workers/tasks.py) only has an execution_id, not the caller's
organization_id — it resolves the organization from the execution row
itself. This is safe specifically because the execution_id is a UUID
generated server-side when the execution was created (never client-
suppliable in a way that lets one org guess another's execution ids), and
the id was already validated against the tenant at creation time in the
API layer. Everywhere in the API layer, the normal tenant-scoped get_by_id
is used instead — this raw variant is intentionally confined to the
worker's internal resolution step.
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.models.execution import ExecutionLog, WorkflowExecution
from app.repositories.base import BaseRepository


class WorkflowExecutionRepository(BaseRepository[WorkflowExecution]):
    def __init__(self, session: AsyncSession):
        super().__init__(WorkflowExecution, session)

    async def get_by_id_raw(self, id: uuid.UUID) -> WorkflowExecution | None:
        stmt = select(WorkflowExecution).where(WorkflowExecution.id == id)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def get_by_id_with_logs(
        self, id: uuid.UUID, organization_id: uuid.UUID
    ) -> WorkflowExecution | None:
        stmt = (
            select(WorkflowExecution)
            .where(WorkflowExecution.id == id, WorkflowExecution.organization_id == organization_id)
            .options(selectinload(WorkflowExecution.logs))
        )
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def list_for_workflow(
        self, workflow_id: uuid.UUID, organization_id: uuid.UUID, *, offset: int = 0, limit: int = 50
    ) -> list[WorkflowExecution]:
        stmt = (
            select(WorkflowExecution)
            .where(
                WorkflowExecution.workflow_id == workflow_id,
                WorkflowExecution.organization_id == organization_id,
            )
            .order_by(WorkflowExecution.created_at.desc())
            .offset(offset)
            .limit(limit)
        )
        result = await self.session.execute(stmt)
        return list(result.scalars().all())


class ExecutionLogRepository:
    def __init__(self, session: AsyncSession):
        self.session = session

    async def create(self, log: ExecutionLog) -> ExecutionLog:
        self.session.add(log)
        await self.session.flush()
        return log

'@
Set-Content -Path "backend\app\repositories\execution.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\repositories\execution.py"

$content = @'
import uuid
from datetime import datetime
from typing import Any

from pydantic import BaseModel, ConfigDict

from app.models.execution import ExecutionStatus, ExecutionTrigger


class ExecutionLogResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    node_id: uuid.UUID | None
    node_type: str
    status: ExecutionStatus
    input_data: dict[str, Any] | None
    output_data: dict[str, Any] | None
    error_message: str | None
    duration_ms: int | None
    created_at: datetime


class ExecutionResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    workflow_id: uuid.UUID
    status: ExecutionStatus
    triggered_by: ExecutionTrigger
    started_at: datetime | None
    completed_at: datetime | None
    duration_ms: int | None
    error_message: str | None
    created_at: datetime


class ExecutionDetailResponse(ExecutionResponse):
    logs: list[ExecutionLogResponse] = []


class TriggerExecutionRequest(BaseModel):
    trigger_payload: dict[str, Any] = {}

'@
Set-Content -Path "backend\app\schemas\execution.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\schemas\execution.py"

$content = @'
"""
Safe condition-expression evaluator.

Design decision: condition nodes store expressions like "confidence >= 0.90"
or "score >= 70" in workflow config, which is written by Admin/Manager users
through the API. Using Python's `eval()` on that string would let any node
config execute arbitrary Python — a real, structural security hole, not a
theoretical one, since node config is exactly the kind of "data that looks
like it's just configuration" that turns into a code-execution bug the
moment someone (or a compromised admin account) writes something malicious
into it.

Instead: parse the expression with `ast.parse` in eval mode, then walk the
resulting tree accepting ONLY a single Compare node — name/constant operands,
comparison operators from a fixed whitelist. Anything else (function calls,
attribute access, imports, arbitrary Python) raises ValueError immediately.
Names resolve against the execution context dict (accumulated node outputs),
never against Python's global/builtin namespace.

This is deliberately narrow — no boolean and/or, no arithmetic. That's a
feature, not a gap: the templates shipped in Phase 4 only need single
comparisons, and every additional grammar feature is additional attack
surface. Extending this later means extending the whitelist explicitly,
not switching to eval() under time pressure.
"""

import ast
import operator

_ALLOWED_OPS = {
    ast.Gt: operator.gt,
    ast.GtE: operator.ge,
    ast.Lt: operator.lt,
    ast.LtE: operator.le,
    ast.Eq: operator.eq,
    ast.NotEq: operator.ne,
}


def evaluate_condition(expression: str, context: dict) -> bool:
    """
    Evaluates a single comparison, e.g. "confidence >= 0.90".
    `context` supplies the value for the left-hand name.
    Raises ValueError for anything outside the whitelisted grammar.
    """
    try:
        tree = ast.parse(expression, mode="eval")
    except SyntaxError as exc:
        raise ValueError(f"Invalid condition expression: {expression!r}") from exc

    node = tree.body
    if not isinstance(node, ast.Compare) or len(node.ops) != 1 or len(node.comparators) != 1:
        raise ValueError(
            f"Condition must be a single comparison (e.g. 'confidence >= 0.9'), got: {expression!r}"
        )

    op_type = type(node.ops[0])
    if op_type not in _ALLOWED_OPS:
        raise ValueError(f"Comparison operator not permitted: {op_type.__name__}")

    left = _resolve_operand(node.left, context)
    right = _resolve_operand(node.comparators[0], context)
    return _ALLOWED_OPS[op_type](left, right)


def _resolve_operand(node: ast.expr, context: dict):
    if isinstance(node, ast.Name):
        if node.id not in context:
            raise ValueError(f"Unknown variable in condition: {node.id!r}")
        return context[node.id]
    if isinstance(node, ast.Constant) and isinstance(node.value, (int, float, str, bool)):
        return node.value
    raise ValueError(f"Unsupported expression element: {ast.dump(node)}")

'@
Set-Content -Path "backend\app\services\execution\condition_evaluator.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\execution\condition_evaluator.py"

$content = @'
"""
AI provider abstraction for executor nodes.

Design decision: one thin function per provider, not a class hierarchy —
there are only two real operations executors need ("send a prompt, get text
back"), and a full Strategy-pattern class hierarchy would be over-engineering
for two branches. If a third provider or a genuinely different operation
shape appears, that's when promoting this to a proper interface earns its
complexity.

Every provider path is honest about missing configuration: no fallback to
a mocked/fake response. An AI node with no key configured is a real failure
a workflow author needs to see, not something to paper over.
"""

from app.core.config import Settings
from app.core.exceptions import ConfigurationError


async def call_ai_provider(provider: str, system_prompt: str, user_content: str, settings: Settings) -> str:
    if provider == "openai":
        return await _call_openai(system_prompt, user_content, settings)
    if provider == "anthropic":
        return await _call_anthropic(system_prompt, user_content, settings)
    raise ConfigurationError(f"Unknown AI provider: '{provider}'. Supported: openai, anthropic.")


async def _call_openai(system_prompt: str, user_content: str, settings: Settings) -> str:
    if not settings.OPENAI_API_KEY:
        raise ConfigurationError(
            "OpenAI is not configured for this workspace. Add an OPENAI_API_KEY to enable this node."
        )
    from openai import AsyncOpenAI

    client = AsyncOpenAI(api_key=settings.OPENAI_API_KEY)
    response = await client.chat.completions.create(
        model="gpt-4o-mini",
        messages=[
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_content},
        ],
    )
    return response.choices[0].message.content or ""


async def _call_anthropic(system_prompt: str, user_content: str, settings: Settings) -> str:
    if not settings.ANTHROPIC_API_KEY:
        raise ConfigurationError(
            "Claude is not configured for this workspace. Add an ANTHROPIC_API_KEY to enable this node."
        )
    from anthropic import AsyncAnthropic

    client = AsyncAnthropic(api_key=settings.ANTHROPIC_API_KEY)
    response = await client.messages.create(
        model="claude-3-5-sonnet-20241022",
        max_tokens=1024,
        system=system_prompt,
        messages=[{"role": "user", "content": user_content}],
    )
    return "".join(block.text for block in response.content if hasattr(block, "text"))

'@
Set-Content -Path "backend\app\services\execution\ai_providers.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\execution\ai_providers.py"

$content = @'
"""
Node executors — the actual work behind each NodeType.

Every executor has the signature `async def executor(ctx: NodeExecutionContext) -> dict`.
The returned dict is merged flat into the running execution context, so a
later node (e.g. a condition) can reference a key an earlier node produced
(e.g. an OCR node returning {"confidence": 0.94} lets a later condition
node evaluate "confidence >= 0.9").

Executors that need external configuration (AI keys, webhook URLs, SMTP)
raise ConfigurationError rather than degrading to a fake success — see
core/exceptions.py docstring. This is the concrete implementation of the
brief's "no fake implementations" requirement at the node level: a node
either genuinely does its job or it fails loudly.
"""

import json
from dataclasses import dataclass, field
from typing import Any

import httpx

from app.core.config import Settings
from app.core.exceptions import ConfigurationError
from app.models.workflow import NodeType
from app.services.execution.ai_providers import call_ai_provider
from app.services.execution.condition_evaluator import evaluate_condition


@dataclass
class NodeExecutionContext:
    config: dict[str, Any]
    context: dict[str, Any]  # accumulated outputs from prior nodes in this run
    settings: Settings
    trigger_payload: dict[str, Any] = field(default_factory=dict)


async def _trigger_passthrough(ctx: NodeExecutionContext) -> dict:
    """Every trigger_* node just confirms it fired and surfaces the trigger payload."""
    return {"triggered": True, **ctx.trigger_payload}


async def _condition(ctx: NodeExecutionContext) -> dict:
    expression = ctx.config.get("expression")
    if not expression:
        raise ConfigurationError("Condition node is missing an 'expression' in its config.")
    passed = evaluate_condition(expression, ctx.context)
    return {"condition_passed": passed}


async def _delay(ctx: NodeExecutionContext) -> dict:
    import asyncio

    seconds = float(ctx.config.get("seconds", 0))
    seconds = max(0.0, min(seconds, 300.0))  # hard cap: a misconfigured delay must not hang a worker indefinitely
    await asyncio.sleep(seconds)
    return {"delayed_seconds": seconds}


async def _http_request(ctx: NodeExecutionContext) -> dict:
    url = ctx.config.get("url")
    if not url:
        raise ConfigurationError("HTTP request node is missing a 'url' in its config.")
    method = ctx.config.get("method", "GET").upper()
    headers = ctx.config.get("headers", {})
    body = ctx.config.get("body")

    async with httpx.AsyncClient(timeout=15.0) as client:
        response = await client.request(method, url, headers=headers, json=body)

    try:
        parsed_body: Any = response.json()
    except (json.JSONDecodeError, ValueError):
        parsed_body = response.text

    return {"http_status": response.status_code, "http_body": parsed_body}


async def _ai_prompt(ctx: NodeExecutionContext) -> dict:
    provider = ctx.config.get("ai_provider", "openai")
    system_prompt = ctx.config.get("system_prompt", "You are a helpful assistant.")
    user_content = json.dumps(ctx.context)
    output_text = await call_ai_provider(provider, system_prompt, user_content, ctx.settings)
    return {"ai_output": output_text}


async def _ai_document_ocr(ctx: NodeExecutionContext) -> dict:
    provider = ctx.config.get("ai_provider", "openai")
    fields = ctx.config.get("extraction_fields", [])
    document_text = ctx.context.get("document_text", ctx.trigger_payload.get("document_text", ""))

    # Asking the model to self-report a confidence figure alongside the extraction is a
    # real, commonly used technique for LLM-based extraction — not a fabricated metric.
    # It's the model's own calibration, surfaced explicitly, not invented by this code.
    system_prompt = (
        "Extract the following fields from the provided document text and return ONLY a JSON "
        f"object with these exact keys: {fields}. Also include a 'confidence' key (0.0-1.0) "
        "reflecting how certain you are in the extraction. Return valid JSON only, no prose."
    )
    output_text = await call_ai_provider(provider, system_prompt, document_text, ctx.settings)

    try:
        parsed = json.loads(output_text)
    except json.JSONDecodeError as exc:
        raise ConfigurationError(
            f"AI provider did not return valid JSON for document extraction: {output_text[:200]}"
        ) from exc

    return parsed


async def _ai_rag_lookup(ctx: NodeExecutionContext) -> dict:
    # Honest limitation: this platform does not yet have a wired knowledge-base /
    # vector-store integration (Chroma or otherwise). Rather than fabricate a
    # retrieval result, this fails clearly until that integration is built.
    raise ConfigurationError(
        "Knowledge base retrieval is not yet connected for this workspace. "
        "RAG lookup requires a configured vector store, planned for a future integration phase."
    )


async def _database_write(ctx: NodeExecutionContext) -> dict:
    table_label = ctx.config.get("table")
    if not table_label:
        raise ConfigurationError("Database write node is missing a 'table' label in its config.")
    # Actual row insertion happens in the engine (it owns the session and the
    # organization/workflow/execution ids this row needs) — this executor just
    # validates config and returns the payload the engine will persist.
    return {"_database_write_table": table_label, "_database_write_payload": dict(ctx.context)}


async def _slack_message(ctx: NodeExecutionContext) -> dict:
    webhook_url = ctx.config.get("webhook_url")
    if not webhook_url:
        raise ConfigurationError(
            "Slack node has no 'webhook_url' configured. Add an incoming webhook URL to enable this node."
        )
    message = ctx.config.get("message") or json.dumps(ctx.context)
    async with httpx.AsyncClient(timeout=10.0) as client:
        response = await client.post(webhook_url, json={"text": message})
    return {"slack_status": response.status_code}


async def _email_send(ctx: NodeExecutionContext) -> dict:
    if not ctx.settings.SMTP_HOST:
        raise ConfigurationError(
            "Email sending is not configured for this workspace yet — this becomes available "
            "once the platform's email service (SMTP settings) is configured."
        )
    # Full SMTP send is implemented alongside the Contact System's email service
    # (a dedicated, provider-agnostic module) rather than duplicated here — see
    # that phase for the real implementation this node will call into.
    raise ConfigurationError("Email sending integration is pending the platform email service.")


async def _google_sheets_append(ctx: NodeExecutionContext) -> dict:
    raise ConfigurationError(
        "Google Sheets is not yet connected for this workspace. This requires OAuth "
        "configuration, planned for a future integration phase."
    )


NODE_EXECUTORS: dict[NodeType, Any] = {
    NodeType.TRIGGER_MANUAL: _trigger_passthrough,
    NodeType.TRIGGER_EMAIL: _trigger_passthrough,
    NodeType.TRIGGER_SCHEDULE: _trigger_passthrough,
    NodeType.TRIGGER_WEBHOOK: _trigger_passthrough,
    NodeType.AI_PROMPT: _ai_prompt,
    NodeType.AI_DOCUMENT_OCR: _ai_document_ocr,
    NodeType.AI_RAG_LOOKUP: _ai_rag_lookup,
    NodeType.CONDITION: _condition,
    NodeType.DELAY: _delay,
    NodeType.HTTP_REQUEST: _http_request,
    NodeType.SLACK_MESSAGE: _slack_message,
    NodeType.GOOGLE_SHEETS_APPEND: _google_sheets_append,
    NodeType.DATABASE_WRITE: _database_write,
    NodeType.EMAIL_SEND: _email_send,
}

'@
Set-Content -Path "backend\app\services\execution\executors.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\execution\executors.py"

$content = @'
"""
WorkflowExecutionEngine — walks a workflow's nodes and runs them.

Current model is strictly linear (nodes run in order_index order). A
condition node evaluating False stops the run rather than branching to an
alternate path — the schema doesn't yet store per-node "next node on
false/true" edges (see models/workflow.py: WorkflowNode docstring flags this
as the addition needed for a true visual-builder branching model). Treating
"condition failed" as "run stops, marked SUCCESS with a note" rather than
FAILED is the honest semantic for now: routing an invoice to manual review
because confidence was low is not an error, it's the workflow doing its job.

Every node's result is logged to ExecutionLog before continuing — even on
failure, the log for the failing node is written before the exception
propagates, so the audit trail always shows exactly which node failed and
why, not just "the workflow failed."
"""

import time
import uuid
from datetime import datetime, timezone

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.exceptions import NotFoundError
from app.models.execution import ExecutionLog, ExecutionStatus, WorkflowExecution
from app.models.workflow_record import WorkflowRecord
from app.repositories.execution import ExecutionLogRepository, WorkflowExecutionRepository
from app.repositories.workflow import WorkflowRepository
from app.services.execution.executors import NODE_EXECUTORS, NodeExecutionContext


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

        workflow = await self.workflow_repo.get_by_id_with_nodes(execution.workflow_id, execution.organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{execution.workflow_id}' not found.")

        execution.status = ExecutionStatus.RUNNING
        execution.started_at = datetime.now(timezone.utc)
        await self.execution_repo.update(execution)
        await self.session.commit()

        # Trigger payload keys are flattened directly into run_context (not just kept
        # nested under _trigger_payload) so the FIRST real node in the pipeline —
        # commonly a condition checking a value the trigger itself provided, e.g. a
        # webhook payload's "confidence" field — can reference it by name. The nested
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
            execution.error_message = str(exc)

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
                    error_message=str(exc),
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

'@
Set-Content -Path "backend\app\services\execution\engine.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\execution\engine.py"

$content = @'
"""
Execution endpoints.

POST .../execute is deliberately synchronous-looking from the client's
perspective but asynchronous under the hood: it creates a PENDING
WorkflowExecution row, dispatches the Celery task, and returns immediately
with status 202 — the client polls GET .../executions/{id} (or a future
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

# Any role except VIEWER can trigger a run — a Viewer can watch execution history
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

'@
Set-Content -Path "backend\app\api\v1\endpoints\executions.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\endpoints\executions.py"

$content = @'
"""
v1 API router — aggregates every endpoint module under one prefix.

Why a dedicated aggregator instead of including each endpoint router
directly in main.py: as Phase 4/5 add workflows, templates, executions,
contact, etc., main.py should not grow a new `app.include_router(...)` line
per feature. This file is the one place that lists "what exists in the API
today" — main.py just mounts this one router once.
"""

from fastapi import APIRouter

from app.api.v1.endpoints import auth, executions, organization, templates, workflows

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(organization.router)
api_router.include_router(templates.router)
api_router.include_router(workflows.router)
api_router.include_router(executions.router)

'@
Set-Content -Path "backend\app\api\v1\router.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\router.py"

$content = @'
"""
Celery application configuration.

Broker and result backend both point at Redis (already provisioned in
docker-compose.dev.yml) — one piece of infrastructure serving two roles is
the right trade-off at this stage; a dedicated RabbitMQ broker is the kind
of thing to introduce when Redis-as-broker actually becomes a throughput
bottleneck, not before.

task_acks_late + worker_prefetch_multiplier=1: a worker acknowledges a task
only after it finishes, and only pulls one task at a time. This means a
worker that crashes mid-execution doesn't lose the task — Celery redelivers
it — at the cost of slightly lower throughput per worker. For workflow
execution specifically (a task that writes ExecutionLog rows and can have
real side effects like sending Slack messages), "don't silently drop a
partially-run workflow" is worth more than raw throughput.
"""

from celery import Celery

from app.core.config import get_settings

settings = get_settings()

celery_app = Celery(
    "flowmind",
    broker=settings.REDIS_URI,
    backend=settings.REDIS_URI,
    include=["app.workers.tasks"],
)

celery_app.conf.update(
    task_serializer="json",
    accept_content=["json"],
    result_serializer="json",
    timezone="UTC",
    enable_utc=True,
    task_acks_late=True,
    worker_prefetch_multiplier=1,
    task_track_started=True,
)

'@
Set-Content -Path "backend\app\workers\celery_app.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\workers\celery_app.py"

$content = @'
"""
Celery task entrypoint for running a workflow execution.

Bridges Celery's sync task model onto the async engine via asyncio.run,
using get_task_db_context (app/core/database.py) — NOT the shared app
engine — because a fresh event loop per task invocation cannot safely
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

'@
Set-Content -Path "backend\app\workers\tasks.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\workers\tasks.py"


# --- Migrations ---
$content = @'
"""add workflow_records table

Revision ID: cc6a4bc3aa3f
Revises: d62dc0576262
Create Date: 2026-07-26 15:28:24.727238
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision: str = "cc6a4bc3aa3f"
down_revision: Union[str, None] = "d62dc0576262"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # ### commands auto generated by Alembic - please adjust! ###
    op.create_table(
        "workflow_records",
        sa.Column("organization_id", sa.UUID(), nullable=False),
        sa.Column("workflow_execution_id", sa.UUID(), nullable=False),
        sa.Column("target_table", sa.String(length=100), nullable=False),
        sa.Column("payload", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("id", sa.UUID(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["organization_id"], ["organizations.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["workflow_execution_id"], ["workflow_executions.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        op.f("ix_workflow_records_organization_id"),
        "workflow_records",
        ["organization_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_workflow_records_target_table"),
        "workflow_records",
        ["target_table"],
        unique=False,
    )
    op.create_index(
        op.f("ix_workflow_records_workflow_execution_id"),
        "workflow_records",
        ["workflow_execution_id"],
        unique=False,
    )
    # ### end Alembic commands ###


def downgrade() -> None:
    # ### commands auto generated by Alembic - please adjust! ###
    op.drop_index(
        op.f("ix_workflow_records_workflow_execution_id"), table_name="workflow_records"
    )
    op.drop_index(
        op.f("ix_workflow_records_target_table"), table_name="workflow_records"
    )
    op.drop_index(
        op.f("ix_workflow_records_organization_id"), table_name="workflow_records"
    )
    op.drop_table("workflow_records")
    # ### end Alembic commands ###

'@
Set-Content -Path "database\migrations\versions\cc6a4bc3aa3f_add_workflow_records_table.py" -Value $content -Encoding utf8
Write-Host "Created: database\migrations\versions\cc6a4bc3aa3f_add_workflow_records_table.py"

$content = @'
"""fix workflow_executions timestamp columns to be timezone-aware

Revision ID: 48d41c966a23
Revises: cc6a4bc3aa3f
Create Date: 2026-07-26 15:29:27.717043
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision: str = "48d41c966a23"
down_revision: Union[str, None] = "cc6a4bc3aa3f"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # ### commands auto generated by Alembic - please adjust! ###
    op.alter_column(
        "workflow_executions",
        "started_at",
        existing_type=postgresql.TIMESTAMP(),
        type_=sa.DateTime(timezone=True),
        existing_nullable=True,
    )
    op.alter_column(
        "workflow_executions",
        "completed_at",
        existing_type=postgresql.TIMESTAMP(),
        type_=sa.DateTime(timezone=True),
        existing_nullable=True,
    )
    # ### end Alembic commands ###


def downgrade() -> None:
    # ### commands auto generated by Alembic - please adjust! ###
    op.alter_column(
        "workflow_executions",
        "completed_at",
        existing_type=sa.DateTime(timezone=True),
        type_=postgresql.TIMESTAMP(),
        existing_nullable=True,
    )
    op.alter_column(
        "workflow_executions",
        "started_at",
        existing_type=sa.DateTime(timezone=True),
        type_=postgresql.TIMESTAMP(),
        existing_nullable=True,
    )
    # ### end Alembic commands ###

'@
Set-Content -Path "database\migrations\versions\48d41c966a23_fix_workflow_executions_timestamp_.py" -Value $content -Encoding utf8
Write-Host "Created: database\migrations\versions\48d41c966a23_fix_workflow_executions_timestamp_.py"

