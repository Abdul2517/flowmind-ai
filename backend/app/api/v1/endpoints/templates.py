"""Template endpoints â€” read-only, any authenticated user regardless of role."""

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

