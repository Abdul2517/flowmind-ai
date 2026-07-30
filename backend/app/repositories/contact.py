"""ContactInquiryRepository â€” extends GlobalRepository (see repositories/base.py)
since contact submissions come from anonymous visitors with no organization."""

import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.contact import ContactInquiry
from app.repositories.base import GlobalRepository


class ContactInquiryRepository(GlobalRepository[ContactInquiry]):
    def __init__(self, session: AsyncSession):
        super().__init__(ContactInquiry, session)

    async def list_all(self, *, offset: int = 0, limit: int = 100) -> list[ContactInquiry]:
        stmt = select(ContactInquiry).order_by(ContactInquiry.created_at.desc()).offset(offset).limit(limit)
        result = await self.session.execute(stmt)
        return list(result.scalars().all())

