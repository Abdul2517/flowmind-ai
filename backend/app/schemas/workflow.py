"""
Workflow and WorkflowNode schemas.

WorkflowCreate.template_id is optional: omitting it creates an empty draft
workflow (the visual-builder-from-scratch path); providing it triggers the
clone-from-template path in WorkflowService. Both are the same endpoint and
the same response shape â€” the branching is a service-layer concern, not two
different API contracts, since from the client's perspective "create a
workflow" is one action regardless of how it's seeded.

NodeConfig stays as a raw dict (not a discriminated union per node_type) for
the same reason WorkflowNode.config is JSONB â€” see models/workflow.py. A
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
    """Lighter-weight shape for list views â€” omits nodes to keep the list endpoint cheap."""

    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    name: str
    status: WorkflowStatus
    template_id: uuid.UUID | None
    created_at: datetime
    updated_at: datetime

