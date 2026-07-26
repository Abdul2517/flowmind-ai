"""
Template schemas.

Templates are read-only from the API's perspective â€” they're platform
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

