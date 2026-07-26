# FlowMind AI - Phase 4 file setup
New-Item -ItemType Directory -Path backend\scripts -Force | Out-Null
New-Item -ItemType Directory -Path backend\app\api\v1\endpoints -Force | Out-Null

$content = @'
"""
Template schemas.

Templates are read-only from the API's perspective — they're platform
catalog data (seeded via database/seeds, not created through a POST
endpoint). There is deliberately no TemplateCreate schema here; if an
admin-authoring UI for templates becomes a real requirement later, that's
a new, explicitly-scoped feature, not something to leave a half-open door
for today.
"""

import uuid
from datetime import datetime
from typing import Any

from pydantic import BaseModel, ConfigDict

from app.models.platform import TemplateCategory


class TemplateResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    slug: str
    name: str
    description: str
    category: TemplateCategory
    icon: str
    default_nodes: list[dict[str, Any]]
    created_at: datetime

'@
Set-Content -Path "backend\app\schemas\template.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\schemas\template.py"

$content = @'
"""
Workflow and WorkflowNode schemas.

WorkflowCreate.template_id is optional: omitting it creates an empty draft
workflow (the visual-builder-from-scratch path); providing it triggers the
clone-from-template path in WorkflowService. Both are the same endpoint and
the same response shape — the branching is a service-layer concern, not two
different API contracts, since from the client's perspective "create a
workflow" is one action regardless of how it's seeded.

NodeConfig stays as a raw dict (not a discriminated union per node_type) for
the same reason WorkflowNode.config is JSONB — see models/workflow.py. A
future phase could tighten this with per-node-type Pydantic models validated
inside the service layer, once the visual builder needs stricter client-side
contracts than "the platform accepts whatever this node type expects."
"""

import uuid
from datetime import datetime
from typing import Any

from pydantic import BaseModel, ConfigDict, Field

from app.models.workflow import NodeType, WorkflowStatus


class WorkflowNodeCreate(BaseModel):
    node_type: NodeType
    label: str = Field(min_length=1, max_length=255)
    order_index: int = Field(ge=0)
    position_x: int = 0
    position_y: int = 0
    config: dict[str, Any] = Field(default_factory=dict)


class WorkflowNodeUpdate(BaseModel):
    label: str | None = Field(default=None, min_length=1, max_length=255)
    order_index: int | None = Field(default=None, ge=0)
    position_x: int | None = None
    position_y: int | None = None
    config: dict[str, Any] | None = None


class WorkflowNodeResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    node_type: NodeType
    label: str
    order_index: int
    position_x: int
    position_y: int
    config: dict[str, Any]


class WorkflowCreate(BaseModel):
    name: str = Field(min_length=1, max_length=255)
    description: str | None = None
    template_id: uuid.UUID | None = None  # if set, clones the template's default_nodes


class WorkflowUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=255)
    description: str | None = None
    status: WorkflowStatus | None = None


class WorkflowResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    organization_id: uuid.UUID
    template_id: uuid.UUID | None
    name: str
    description: str | None
    status: WorkflowStatus
    created_at: datetime
    updated_at: datetime
    nodes: list[WorkflowNodeResponse] = []


class WorkflowListItem(BaseModel):
    """Lighter-weight shape for list views — omits nodes to keep the list endpoint cheap."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    name: str
    status: WorkflowStatus
    template_id: uuid.UUID | None
    created_at: datetime
    updated_at: datetime

'@
Set-Content -Path "backend\app\schemas\workflow.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\schemas\workflow.py"

$content = @'
"""
TemplateRepository.

Templates are platform-wide catalog data, not tenant data — every
organization sees the same template list. This is the second (and last,
for now) legitimate use of a non-tenant-scoped repository, alongside
ContactInquiry. Unlike ContactInquiry it doesn't extend GlobalRepository's
generic CRUD because templates are read-only from the API (see
schemas/template.py) — this class only exposes read methods on purpose,
so there's no `create`/`update` here for a route to accidentally call.
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.platform import Template


class TemplateRepository:
    def __init__(self, session: AsyncSession):
        self.session = session

    async def list_active(self) -> list[Template]:
        stmt = select(Template).where(Template.is_active.is_(True)).order_by(Template.name)
        result = await self.session.execute(stmt)
        return list(result.scalars().all())

    async def get_by_slug(self, slug: str) -> Template | None:
        stmt = select(Template).where(Template.slug == slug)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def get_by_id(self, id: uuid.UUID) -> Template | None:
        stmt = select(Template).where(Template.id == id)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

'@
Set-Content -Path "backend\app\repositories\template.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\repositories\template.py"

$content = @'
"""
WorkflowRepository.

get_by_id_with_nodes uses selectinload to eagerly fetch a workflow's nodes
in the same round trip. Plain BaseRepository.get_by_id would leave `.nodes`
unloaded, and accessing it later outside an active session (e.g. during
Pydantic serialization after the session context has closed) raises
SQLAlchemy's MissingGreenlet/DetachedInstance error under async — this is a
common async-ORM footgun, so the eager-load path is the one the workflow
detail endpoint uses deliberately, not an oversight.

list() intentionally overrides the base implementation to also exclude
soft-deleted workflows (is_deleted) — BaseRepository's generic list() has
no concept of soft delete since not every model has that column.
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.models.workflow import Workflow
from app.repositories.base import BaseRepository


class WorkflowRepository(BaseRepository[Workflow]):
    def __init__(self, session: AsyncSession):
        super().__init__(Workflow, session)

    async def get_by_id_with_nodes(self, id: uuid.UUID, organization_id: uuid.UUID) -> Workflow | None:
        stmt = (
            select(Workflow)
            .where(Workflow.id == id, Workflow.organization_id == organization_id, Workflow.is_deleted.is_(False))
            .options(selectinload(Workflow.nodes))
        )
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def list_active(
        self, organization_id: uuid.UUID, *, offset: int = 0, limit: int = 50
    ) -> list[Workflow]:
        stmt = (
            select(Workflow)
            .where(Workflow.organization_id == organization_id, Workflow.is_deleted.is_(False))
            .order_by(Workflow.created_at.desc())
            .offset(offset)
            .limit(limit)
        )
        result = await self.session.execute(stmt)
        return list(result.scalars().all())

'@
Set-Content -Path "backend\app\repositories\workflow.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\repositories\workflow.py"

$content = @'
"""
WorkflowNodeRepository.

WorkflowNode has no organization_id column of its own (see models/workflow.py
— it only has workflow_id). Tenant safety for nodes is therefore enforced by
always joining through Workflow's organization_id, never by trusting a bare
node id. This repository's methods all take workflow_id explicitly rather
than extending BaseRepository, because BaseRepository's contract assumes the
model itself carries organization_id — WorkflowNode doesn't, by design (a
node's tenant is implied by its parent, not duplicated onto every row).
"""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.workflow import Workflow, WorkflowNode


class WorkflowNodeRepository:
    def __init__(self, session: AsyncSession):
        self.session = session

    async def get_by_id(
        self, node_id: uuid.UUID, workflow_id: uuid.UUID, organization_id: uuid.UUID
    ) -> WorkflowNode | None:
        stmt = (
            select(WorkflowNode)
            .join(Workflow, WorkflowNode.workflow_id == Workflow.id)
            .where(
                WorkflowNode.id == node_id,
                WorkflowNode.workflow_id == workflow_id,
                Workflow.organization_id == organization_id,
            )
        )
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def create(self, node: WorkflowNode) -> WorkflowNode:
        self.session.add(node)
        await self.session.flush()
        return node

    async def update(self, node: WorkflowNode) -> WorkflowNode:
        await self.session.flush()
        return node

    async def delete(self, node: WorkflowNode) -> None:
        await self.session.delete(node)
        await self.session.flush()

'@
Set-Content -Path "backend\app\repositories\workflow_node.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\repositories\workflow_node.py"

$content = @'
"""TemplateService — thin by design; templates are read-only, so there's
barely any business logic here beyond the not-found check. Still gets its
own service (rather than the route calling the repository directly) to keep
the "routes never touch repositories" rule uniform across the codebase —
consistency here is worth more than saving one file for a trivial case."""

import uuid

from app.core.exceptions import NotFoundError
from app.models.platform import Template
from app.repositories.template import TemplateRepository


class TemplateService:
    def __init__(self, template_repo: TemplateRepository):
        self.template_repo = template_repo

    async def list_templates(self) -> list[Template]:
        return await self.template_repo.list_active()

    async def get_template(self, template_id: uuid.UUID) -> Template:
        template = await self.template_repo.get_by_id(template_id)
        if template is None:
            raise NotFoundError(f"Template '{template_id}' not found.")
        return template

'@
Set-Content -Path "backend\app\services\template_service.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\template_service.py"

$content = @'
"""
WorkflowService — business logic for workflows and their nodes.

The template-cloning logic here is the concrete payoff of the "workflow-as-
data" schema decision from Phase 2: cloning a template is just reading its
default_nodes JSON and writing WorkflowNode rows — no template-specific code
path, no special-casing per template. Adding the 7 future templates
(Lead Generation, Email Assistant, etc.) means inserting new Template rows
with their own default_nodes shape; this method does not change.
"""

import uuid

from app.core.exceptions import NotFoundError
from app.models.user import User
from app.models.workflow import Workflow, WorkflowNode
from app.repositories.template import TemplateRepository
from app.repositories.workflow import WorkflowRepository
from app.repositories.workflow_node import WorkflowNodeRepository
from app.schemas.workflow import WorkflowCreate, WorkflowNodeCreate, WorkflowNodeUpdate, WorkflowUpdate


class WorkflowService:
    def __init__(
        self,
        workflow_repo: WorkflowRepository,
        node_repo: WorkflowNodeRepository,
        template_repo: TemplateRepository,
    ):
        self.workflow_repo = workflow_repo
        self.node_repo = node_repo
        self.template_repo = template_repo

    async def create_workflow(self, data: WorkflowCreate, current_user: User) -> Workflow:
        workflow = Workflow(
            organization_id=current_user.organization_id,
            created_by_id=current_user.id,
            template_id=data.template_id,
            name=data.name,
            description=data.description,
        )
        await self.workflow_repo.create(workflow)

        if data.template_id is not None:
            template = await self.template_repo.get_by_id(data.template_id)
            if template is None:
                raise NotFoundError(f"Template '{data.template_id}' not found.")
            for node_def in template.default_nodes:
                node = WorkflowNode(
                    workflow_id=workflow.id,
                    node_type=node_def["node_type"],
                    label=node_def["label"],
                    order_index=node_def["order_index"],
                    position_x=node_def.get("position_x", 0),
                    position_y=node_def.get("position_y", 0),
                    config=node_def.get("config", {}),
                )
                await self.node_repo.create(node)

        # Re-fetch with nodes eagerly loaded so the response includes them
        # in one consistent shape, whether cloned from a template or empty.
        return await self.workflow_repo.get_by_id_with_nodes(workflow.id, current_user.organization_id)

    async def get_workflow(self, workflow_id: uuid.UUID, organization_id: uuid.UUID) -> Workflow:
        workflow = await self.workflow_repo.get_by_id_with_nodes(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")
        return workflow

    async def list_workflows(
        self, organization_id: uuid.UUID, *, offset: int = 0, limit: int = 50
    ) -> list[Workflow]:
        return await self.workflow_repo.list_active(organization_id, offset=offset, limit=limit)

    async def update_workflow(
        self, workflow_id: uuid.UUID, data: WorkflowUpdate, organization_id: uuid.UUID
    ) -> Workflow:
        workflow = await self.workflow_repo.get_by_id(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")

        if data.name is not None:
            workflow.name = data.name
        if data.description is not None:
            workflow.description = data.description
        if data.status is not None:
            workflow.status = data.status

        await self.workflow_repo.update(workflow)
        return await self.workflow_repo.get_by_id_with_nodes(workflow_id, organization_id)

    async def delete_workflow(self, workflow_id: uuid.UUID, organization_id: uuid.UUID) -> None:
        """Soft delete — see models/workflow.py docstring for why we never hard-delete."""
        workflow = await self.workflow_repo.get_by_id(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")
        workflow.is_deleted = True
        await self.workflow_repo.update(workflow)

    async def add_node(
        self, workflow_id: uuid.UUID, data: WorkflowNodeCreate, organization_id: uuid.UUID
    ) -> WorkflowNode:
        workflow = await self.workflow_repo.get_by_id(workflow_id, organization_id)
        if workflow is None:
            raise NotFoundError(f"Workflow '{workflow_id}' not found.")

        node = WorkflowNode(
            workflow_id=workflow_id,
            node_type=data.node_type,
            label=data.label,
            order_index=data.order_index,
            position_x=data.position_x,
            position_y=data.position_y,
            config=data.config,
        )
        return await self.node_repo.create(node)

    async def update_node(
        self, workflow_id: uuid.UUID, node_id: uuid.UUID, data: WorkflowNodeUpdate, organization_id: uuid.UUID
    ) -> WorkflowNode:
        node = await self.node_repo.get_by_id(node_id, workflow_id, organization_id)
        if node is None:
            raise NotFoundError(f"Node '{node_id}' not found in workflow '{workflow_id}'.")

        if data.label is not None:
            node.label = data.label
        if data.order_index is not None:
            node.order_index = data.order_index
        if data.position_x is not None:
            node.position_x = data.position_x
        if data.position_y is not None:
            node.position_y = data.position_y
        if data.config is not None:
            node.config = data.config

        return await self.node_repo.update(node)

    async def delete_node(self, workflow_id: uuid.UUID, node_id: uuid.UUID, organization_id: uuid.UUID) -> None:
        node = await self.node_repo.get_by_id(node_id, workflow_id, organization_id)
        if node is None:
            raise NotFoundError(f"Node '{node_id}' not found in workflow '{workflow_id}'.")
        await self.node_repo.delete(node)

'@
Set-Content -Path "backend\app\services\workflow_service.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\workflow_service.py"

$content = @'
"""Template endpoints — read-only, any authenticated user regardless of role."""

import uuid

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user
from app.core.database import get_db
from app.models.platform import Template
from app.models.user import User
from app.repositories.template import TemplateRepository
from app.schemas.template import TemplateResponse
from app.services.template_service import TemplateService

router = APIRouter(prefix="/templates", tags=["templates"])


def get_template_service(db: AsyncSession = Depends(get_db)) -> TemplateService:
    return TemplateService(TemplateRepository(db))


@router.get("", response_model=list[TemplateResponse])
async def list_templates(
    _current_user: User = Depends(get_current_user),
    service: TemplateService = Depends(get_template_service),
) -> list[Template]:
    return await service.list_templates()


@router.get("/{template_id}", response_model=TemplateResponse)
async def get_template(
    template_id: uuid.UUID,
    _current_user: User = Depends(get_current_user),
    service: TemplateService = Depends(get_template_service),
) -> Template:
    return await service.get_template(template_id)

'@
Set-Content -Path "backend\app\api\v1\endpoints\templates.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\endpoints\templates.py"

$content = @'
"""
Workflow endpoints — the first routes in the codebase that actually gate
by role. Read routes (list/get) accept any authenticated user; write routes
(create/update/delete, node management) require ADMIN or MANAGER via
`require_role`. This is deliberate: a VIEWER or EMPLOYEE should be able to
see a workflow their team built without being able to change it.
"""

import uuid

from fastapi import APIRouter, Depends, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, require_role
from app.core.database import get_db
from app.models.user import User, UserRole
from app.models.workflow import Workflow, WorkflowNode
from app.repositories.template import TemplateRepository
from app.repositories.workflow import WorkflowRepository
from app.repositories.workflow_node import WorkflowNodeRepository
from app.schemas.workflow import (
    WorkflowCreate,
    WorkflowListItem,
    WorkflowNodeCreate,
    WorkflowNodeResponse,
    WorkflowNodeUpdate,
    WorkflowResponse,
    WorkflowUpdate,
)
from app.services.workflow_service import WorkflowService

router = APIRouter(prefix="/workflows", tags=["workflows"])

_can_edit = require_role(UserRole.ADMIN, UserRole.MANAGER)


def get_workflow_service(db: AsyncSession = Depends(get_db)) -> WorkflowService:
    return WorkflowService(WorkflowRepository(db), WorkflowNodeRepository(db), TemplateRepository(db))


@router.post("", response_model=WorkflowResponse, status_code=status.HTTP_201_CREATED)
async def create_workflow(
    data: WorkflowCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> Workflow:
    workflow = await service.create_workflow(data, current_user)
    await db.commit()
    return workflow


@router.get("", response_model=list[WorkflowListItem])
async def list_workflows(
    offset: int = 0,
    limit: int = 50,
    current_user: User = Depends(get_current_user),
    service: WorkflowService = Depends(get_workflow_service),
) -> list[Workflow]:
    return await service.list_workflows(current_user.organization_id, offset=offset, limit=limit)


@router.get("/{workflow_id}", response_model=WorkflowResponse)
async def get_workflow(
    workflow_id: uuid.UUID,
    current_user: User = Depends(get_current_user),
    service: WorkflowService = Depends(get_workflow_service),
) -> Workflow:
    return await service.get_workflow(workflow_id, current_user.organization_id)


@router.patch("/{workflow_id}", response_model=WorkflowResponse)
async def update_workflow(
    workflow_id: uuid.UUID,
    data: WorkflowUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> Workflow:
    workflow = await service.update_workflow(workflow_id, data, current_user.organization_id)
    await db.commit()
    return workflow


@router.delete("/{workflow_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_workflow(
    workflow_id: uuid.UUID,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(require_role(UserRole.ADMIN)),  # only admins can delete, not managers
    service: WorkflowService = Depends(get_workflow_service),
) -> None:
    await service.delete_workflow(workflow_id, current_user.organization_id)
    await db.commit()


@router.post("/{workflow_id}/nodes", response_model=WorkflowNodeResponse, status_code=status.HTTP_201_CREATED)
async def add_node(
    workflow_id: uuid.UUID,
    data: WorkflowNodeCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> WorkflowNode:
    node = await service.add_node(workflow_id, data, current_user.organization_id)
    await db.commit()
    return node


@router.patch("/{workflow_id}/nodes/{node_id}", response_model=WorkflowNodeResponse)
async def update_node(
    workflow_id: uuid.UUID,
    node_id: uuid.UUID,
    data: WorkflowNodeUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> WorkflowNode:
    node = await service.update_node(workflow_id, node_id, data, current_user.organization_id)
    await db.commit()
    return node


@router.delete("/{workflow_id}/nodes/{node_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_node(
    workflow_id: uuid.UUID,
    node_id: uuid.UUID,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(_can_edit),
    service: WorkflowService = Depends(get_workflow_service),
) -> None:
    await service.delete_node(workflow_id, node_id, current_user.organization_id)
    await db.commit()

'@
Set-Content -Path "backend\app\api\v1\endpoints\workflows.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\endpoints\workflows.py"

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

from app.api.v1.endpoints import auth, templates, workflows

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(templates.router)
api_router.include_router(workflows.router)

'@
Set-Content -Path "backend\app\api\v1\router.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\router.py"

$content = @'
"""
Seed script — inserts the 3 flagship templates as catalog data.

Run manually (idempotent — safe to re-run, upserts by slug):
    python -m scripts.seed_templates

This is deliberately a standalone script, not a migration. Migrations
should only ever change schema; seeding reference/catalog data through
Alembic is a common anti-pattern because it couples data lifecycle to
schema lifecycle (rolling back a migration would delete seed data that
has nothing to do with the schema change being reverted).
"""

import asyncio

from sqlalchemy import select

from app.core.database import AsyncSessionLocal
from app.models.platform import Template, TemplateCategory

TEMPLATES = [
    {
        "slug": "invoice-processing",
        "name": "Invoice Processing",
        "description": (
            "OCR extracts vendor, line items, and totals from any invoice format, "
            "validates against a confidence threshold, and writes straight to your ledger."
        ),
        "category": TemplateCategory.DOCUMENT_AI,
        "icon": "file-text",
        "default_nodes": [
            {
                "node_type": "trigger_email",
                "label": "Email received",
                "order_index": 0,
                "position_x": 40, "position_y": 70,
                "config": {"trigger_address": "inbound@vendor"},
            },
            {
                "node_type": "ai_document_ocr",
                "label": "Document AI / OCR",
                "order_index": 1,
                "position_x": 360, "position_y": 70,
                "config": {
                    "ai_provider": "openai",
                    "extraction_fields": ["vendor_name", "invoice_total", "due_date", "line_items"],
                    "confidence_threshold": 0.90,
                },
            },
            {
                "node_type": "condition",
                "label": "Confidence check",
                "order_index": 2,
                "position_x": 680, "position_y": 70,
                "config": {"expression": "confidence >= 0.90"},
            },
            {
                "node_type": "database_write",
                "label": "Insert into invoices table",
                "order_index": 3,
                "position_x": 840, "position_y": 230,
                "config": {"table": "invoices"},
            },
        ],
    },
    {
        "slug": "customer-support-agent",
        "name": "Customer Support Agent",
        "description": (
            "Answers from your knowledge base across email, chat, and Slack — "
            "escalates to a human whenever confidence drops below threshold."
        ),
        "category": TemplateCategory.CUSTOMER_SUPPORT,
        "icon": "message-circle",
        "default_nodes": [
            {
                "node_type": "trigger_webhook",
                "label": "Support request received",
                "order_index": 0,
                "position_x": 40, "position_y": 70,
                "config": {"channels": ["email", "chat", "slack"]},
            },
            {
                "node_type": "ai_rag_lookup",
                "label": "Knowledge base lookup",
                "order_index": 1,
                "position_x": 320, "position_y": 70,
                "config": {"knowledge_base_id": None, "top_k": 5},
            },
            {
                "node_type": "condition",
                "label": "Confidence check",
                "order_index": 2,
                "position_x": 600, "position_y": 70,
                "config": {"expression": "confidence >= 0.80"},
            },
            {
                "node_type": "ai_prompt",
                "label": "Draft reply",
                "order_index": 3,
                "position_x": 880, "position_y": 20,
                "config": {"ai_provider": "anthropic", "system_prompt": "Answer using only the retrieved context."},
            },
            {
                "node_type": "email_send",
                "label": "Send reply",
                "order_index": 4,
                "position_x": 1140, "position_y": 20,
                "config": {},
            },
            {
                "node_type": "slack_message",
                "label": "Escalate to human",
                "order_index": 5,
                "position_x": 880, "position_y": 180,
                "config": {"channel": "#support-escalations"},
            },
        ],
    },
    {
        "slug": "resume-screening",
        "name": "Resume Screening & ATS",
        "description": (
            "Parses resumes against your job criteria, scores and ranks every candidate, "
            "and routes top matches directly to your hiring pipeline."
        ),
        "category": TemplateCategory.HR_RECRUITING,
        "icon": "clipboard-list",
        "default_nodes": [
            {
                "node_type": "trigger_webhook",
                "label": "Application submitted",
                "order_index": 0,
                "position_x": 40, "position_y": 70,
                "config": {},
            },
            {
                "node_type": "ai_document_ocr",
                "label": "Parse resume",
                "order_index": 1,
                "position_x": 320, "position_y": 70,
                "config": {"extraction_fields": ["name", "email", "skills", "experience_years", "education"]},
            },
            {
                "node_type": "ai_prompt",
                "label": "Score against criteria",
                "order_index": 2,
                "position_x": 600, "position_y": 70,
                "config": {"ai_provider": "openai", "scoring_criteria": []},
            },
            {
                "node_type": "condition",
                "label": "Score threshold",
                "order_index": 3,
                "position_x": 880, "position_y": 70,
                "config": {"expression": "score >= 70"},
            },
            {
                "node_type": "database_write",
                "label": "Add to candidate pipeline",
                "order_index": 4,
                "position_x": 1140, "position_y": 70,
                "config": {"table": "candidates"},
            },
        ],
    },
]


async def seed_templates() -> None:
    async with AsyncSessionLocal() as session:
        for tpl_data in TEMPLATES:
            existing = await session.execute(select(Template).where(Template.slug == tpl_data["slug"]))
            existing_row = existing.scalar_one_or_none()
            if existing_row is not None:
                for key, value in tpl_data.items():
                    setattr(existing_row, key, value)
                print(f"Updated template: {tpl_data['slug']}")
            else:
                session.add(Template(**tpl_data))
                print(f"Created template: {tpl_data['slug']}")
        await session.commit()


if __name__ == "__main__":
    asyncio.run(seed_templates())

'@
Set-Content -Path "backend\scripts\seed_templates.py" -Value $content -Encoding utf8
Write-Host "Created: backend\scripts\seed_templates.py"

