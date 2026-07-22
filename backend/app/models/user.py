"""
User and Organization models.

Design decision: multi-tenancy via an organization_id foreign key on every
tenant-scoped table (row-level multi-tenancy), rather than a separate database
or schema per customer.

Why this over schema-per-tenant or database-per-tenant:
  - Schema/DB-per-tenant gives the strongest isolation but does not scale
    operationally past a few hundred tenants — migrations must run N times,
    connection pooling multiplies, and cross-tenant analytics become
    federated queries.
  - Row-level tenancy with a mandatory organization_id + an ORM-level guard
    (see BaseRepository) scales to millions of tenants on one schema, at the
    cost of needing rigorous discipline that every query is tenant-scoped.
  - For a commercial SaaS at FlowMind's stage, this is the standard choice
    (Stripe, Linear, Notion all use row-level tenancy). If a future enterprise
    customer requires physical data isolation, that becomes a per-customer
    exception (dedicated DB), not the default architecture.

Common mistake this avoids: forgetting a WHERE organization_id = :org_id on
one query path, which leaks data across tenants. We defend against this by
never exposing a raw "get by id" without an org filter in the repository
layer — see repositories/base.py.
"""

import enum
import uuid

from sqlalchemy import Boolean, Enum as SAEnum, ForeignKey, String
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.models.base import TimestampMixin, UUIDMixin


class UserRole(str, enum.Enum):
    ADMIN = "admin"
    MANAGER = "manager"
    EMPLOYEE = "employee"
    VIEWER = "viewer"


class Organization(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "organizations"

    name: Mapped[str] = mapped_column(String(255), nullable=False)
    slug: Mapped[str] = mapped_column(String(255), unique=True, nullable=False, index=True)
    plan: Mapped[str] = mapped_column(String(50), default="free", nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    users: Mapped[list["User"]] = relationship(back_populates="organization", cascade="all, delete-orphan")
    workflows: Mapped[list["Workflow"]] = relationship(back_populates="organization", cascade="all, delete-orphan")


class User(Base, UUIDMixin, TimestampMixin):
    __tablename__ = "users"

    organization_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("organizations.id", ondelete="CASCADE"), nullable=False, index=True
    )
    email: Mapped[str] = mapped_column(String(255), unique=True, nullable=False, index=True)
    hashed_password: Mapped[str | None] = mapped_column(String(255), nullable=True)  # nullable: OAuth-only users
    full_name: Mapped[str] = mapped_column(String(255), nullable=False)
    role: Mapped[UserRole] = mapped_column(SAEnum(UserRole), default=UserRole.EMPLOYEE, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_verified: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    google_id: Mapped[str | None] = mapped_column(String(255), unique=True, nullable=True, index=True)

    organization: Mapped["Organization"] = relationship(back_populates="users")
