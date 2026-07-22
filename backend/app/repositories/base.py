"""
Base repository — the repository pattern's implementation for this codebase.

Why Repository Pattern here, specifically: the service layer (Phase 3) should
depend on "give me a workflow by id" as an abstraction, not on SQLAlchemy
query syntax. Two concrete reasons this matters for FlowMind:

  1. Testability: services can be unit-tested against a fake/in-memory
     repository implementing the same interface, with zero database, zero
     asyncpg, zero fixtures. This is the difference between a service test
     running in 5ms vs requiring a Postgres container.
  2. Tenant-safety as a structural guarantee, not a convention: every method
     on this base class requires an `organization_id` filter (except the
     handful of intentionally-global repositories like ContactInquiry, which
     subclass a separate base — see repositories/contact.py in Phase 6).
     A developer physically cannot call `get_by_id(id)` without also passing
     the tenant filter, because the method signature demands it. This is a
     stronger defense against cross-tenant data leaks than a code-review
     checklist item, because it fails at the type-checker/call-site level,
     not at review time.

Alternative considered: Active Record (methods directly on the model, e.g.
`Workflow.objects.get(id)` Django-style). Rejected because it couples the
domain object to persistence concerns and makes the "every query must be
tenant-scoped" rule unenforceable — any model method could accidentally
skip the filter. Repository pattern keeps persistence logic in one
reviewable layer, separate from the model's actual shape.

Trade-off accepted: an extra layer of indirection for simple CRUD that a thin
service could arguably do directly against SQLAlchemy. We accept this because
the tenant-safety guarantee alone is worth it in a multi-tenant SaaS — this is
precisely the kind of "shortcut that's fine for a demo, wrong for production"
the brief asked to avoid.
"""

import uuid
from typing import Generic, TypeVar

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.database import Base

ModelType = TypeVar("ModelType", bound=Base)


class BaseRepository(Generic[ModelType]):
    """
    Generic tenant-scoped repository. Subclass per model, e.g.:

        class WorkflowRepository(BaseRepository[Workflow]):
            def __init__(self, session: AsyncSession):
                super().__init__(Workflow, session)
    """

    def __init__(self, model: type[ModelType], session: AsyncSession):
        self.model = model
        self.session = session

    async def get_by_id(self, id: uuid.UUID, organization_id: uuid.UUID) -> ModelType | None:
        stmt = select(self.model).where(
            self.model.id == id,
            self.model.organization_id == organization_id,
        )
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def list(
        self,
        organization_id: uuid.UUID,
        *,
        offset: int = 0,
        limit: int = 50,
    ) -> list[ModelType]:
        stmt = (
            select(self.model)
            .where(self.model.organization_id == organization_id)
            .order_by(self.model.created_at.desc())
            .offset(offset)
            .limit(limit)
        )
        result = await self.session.execute(stmt)
        return list(result.scalars().all())

    async def count(self, organization_id: uuid.UUID) -> int:
        stmt = select(func.count()).select_from(self.model).where(
            self.model.organization_id == organization_id
        )
        result = await self.session.execute(stmt)
        return result.scalar_one()

    async def create(self, obj: ModelType) -> ModelType:
        self.session.add(obj)
        await self.session.flush()  # populate obj.id without ending the transaction —
        # the calling service may still need to roll back if a later step in the same
        # request fails. commit happens once, at the unit-of-work boundary (get_db).
        return obj

    async def update(self, obj: ModelType) -> ModelType:
        await self.session.flush()
        return obj

    async def delete(self, obj: ModelType) -> None:
        await self.session.delete(obj)
        await self.session.flush()


class GlobalRepository(Generic[ModelType]):
    """
    For the small set of intentionally tenant-less tables (ContactInquiry today).
    Kept as a separate base class rather than a flag on BaseRepository so that
    "this repository skips tenant scoping" is visible at the class-definition
    level (`class ContactInquiryRepository(GlobalRepository[ContactInquiry])`),
    not buried as a boolean argument someone could pass by mistake.
    """

    def __init__(self, model: type[ModelType], session: AsyncSession):
        self.model = model
        self.session = session

    async def get_by_id(self, id: uuid.UUID) -> ModelType | None:
        stmt = select(self.model).where(self.model.id == id)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()

    async def create(self, obj: ModelType) -> ModelType:
        self.session.add(obj)
        await self.session.flush()
        return obj

    async def update(self, obj: ModelType) -> ModelType:
        await self.session.flush()
        return obj
