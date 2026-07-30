import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, EmailStr, Field

from app.models.contact import InquiryStatus


class ContactCreate(BaseModel):
    name: str = Field(min_length=1, max_length=255)
    email: EmailStr
    company: str | None = Field(default=None, max_length=255)
    subject: str = Field(min_length=1, max_length=255)
    message: str = Field(min_length=1)
    # Honeypot field: a real visitor never fills this in (it's hidden via CSS in
    # the actual form); a bot filling every field on the page will. If this
    # arrives non-empty, the submission is silently marked spam instead of
    # rejected outright â€” rejecting tips off the bot that the honeypot exists.
    website: str = Field(default="", max_length=255)


class ContactStatusUpdate(BaseModel):
    status: InquiryStatus
    admin_notes: str | None = None


class ContactResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    name: str
    email: str
    company: str | None
    subject: str
    message: str
    status: InquiryStatus
    admin_notes: str | None
    created_at: datetime

