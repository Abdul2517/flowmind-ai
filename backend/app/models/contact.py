"""
ContactInquiry model — backs the public contact form.

Design decision: this table is deliberately NOT organization-scoped. Contact
submissions come from anonymous visitors who don't have an account yet — the
entire multi-tenancy model (organization_id everywhere) doesn't apply here.
It's the one table in the schema that's intentionally global, reviewed by
platform admins, not by a customer's organization.

Fields for spam defense (`honeypot_triggered`, `ip_address`, `submission_count_1h`
handled at the service layer, not stored per-row) keep this table itself simple —
rate limiting state lives in Redis (Phase 6), not Postgres, because it's
high-write, short-lived, and unrelated to the durable inquiry record.
"""

import enum
import uuid

from sqlalchemy import Boolean, Enum as SAEnum, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.core.database import Base
from app.models.base import TimestampMixin, UUIDMixin


class InquiryStatus(str, enum.Enum):
    NEW = "new"
    IN_PROGRESS = "in_progress"
    RESOLVED = "resolved"
    SPAM = "spam"


class ContactInquiry(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "contact_inquiries"

    name: Mapped[str] = mapped_column(String(255), nullable=False)
    email: Mapped[str] = mapped_column(String(255), nullable=False, index=True)
    company: Mapped[str | None] = mapped_column(String(255), nullable=True)
    subject: Mapped[str] = mapped_column(String(255), nullable=False)
    message: Mapped[str] = mapped_column(Text, nullable=False)

    status: Mapped[InquiryStatus] = mapped_column(
        SAEnum(InquiryStatus), default=InquiryStatus.NEW, nullable=False, index=True
    )
    admin_notes: Mapped[str | None] = mapped_column(Text, nullable=True)

    ip_address: Mapped[str | None] = mapped_column(String(64), nullable=True)
    user_agent: Mapped[str | None] = mapped_column(String(500), nullable=True)
    honeypot_triggered: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)

    confirmation_email_sent: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    notification_email_sent: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
