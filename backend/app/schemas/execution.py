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

