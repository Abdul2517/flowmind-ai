"""
Shared base mixin for all ORM models.

Design decision: UUID primary keys instead of auto-increment integers.
Rationale for a multi-tenant SaaS specifically:
  - IDs are safe to expose in URLs/APIs without leaking business intelligence
    (an incrementing int leaks "how many workflows exist total," which
    reveals customer count / growth rate to anyone probing the API).
  - UUIDs can be generated client-side or in a distributed worker before an
    insert, which matters once you shard the DB or run multi-region — an
    identity column ties you to a single writer.
Trade-off accepted: UUIDs are 16 bytes vs 4/8 for int, and index locality is
worse (random insert order). At this stage that cost is negligible next to
the security and scalability benefit; if write volume ever became extreme we
would move to UUIDv7 (time-ordered) rather than abandon UUIDs.
"""

import uuid
from datetime import datetime

from sqlalchemy import DateTime, func
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column


class TimestampMixin:
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False
    )


class UUIDMixin:
    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
