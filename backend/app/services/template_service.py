"""TemplateService â€” thin by design; templates are read-only, so there's
barely any business logic here beyond the not-found check. Still gets its
own service (rather than the route calling the repository directly) to keep
the "routes never touch repositories" rule uniform across the codebase â€”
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

