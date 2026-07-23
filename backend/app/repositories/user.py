"""
UserRepository — concrete repository for the User model.

Contains the one deliberate exception to BaseRepository's mandatory tenant
scoping: `get_by_email`. Login is the entry point where a client proves who
they are before the system knows which organization they belong to — there
is no organization_id to scope by yet. This is safe specifically because
`User.email` has a database-level UNIQUE constraint (see models/user.py),
so "look up by email" can never return another tenant's data by accident;
it returns at most one row, globally.
"""

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.user import User
from app.repositories.base import BaseRepository


class UserRepository(BaseRepository[User]):
    def __init__(self, session: AsyncSession):
        super().__init__(User, session)

    async def get_by_email(self, email: str) -> User | None:
        """
        Intentionally NOT organization-scoped — see module docstring.
        Used only by the authentication flow.
        """
        stmt = select(User).where(User.email == email)
        result = await self.session.execute(stmt)
        return result.scalar_one_or_none()