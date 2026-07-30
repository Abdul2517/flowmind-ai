"""
Contact endpoints.

POST /contact is deliberately the only unauthenticated write endpoint in
the whole API â€” every other POST/PATCH/DELETE requires a logged-in user.
This is correct: the entire point of a contact form is that the visitor
doesn't have an account yet.
"""

import uuid

from fastapi import APIRouter, Depends, Request, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import require_role
from app.core.config import get_settings
from app.core.database import get_db
from app.models.contact import ContactInquiry
from app.models.user import User, UserRole
from app.repositories.contact import ContactInquiryRepository
from app.schemas.contact import ContactCreate, ContactResponse, ContactStatusUpdate
from app.services.contact_service import ContactService
from app.services.email_service import EmailService

from app.main import limiter

router = APIRouter(prefix="/contact", tags=["contact"])


def get_contact_service(db: AsyncSession = Depends(get_db)) -> ContactService:
    settings = get_settings()
    return ContactService(ContactInquiryRepository(db), EmailService(settings), settings.CONTACT_NOTIFICATION_EMAIL)


@router.post("", response_model=ContactResponse, status_code=status.HTTP_201_CREATED)
@limiter.limit("5/hour")  # public, unauthenticated write endpoint â€” the one route that most needs IP throttling
async def submit_contact_form(
    request: Request,
    data: ContactCreate,
    db: AsyncSession = Depends(get_db),
    service: ContactService = Depends(get_contact_service),
) -> ContactInquiry:
    inquiry = await service.submit(data, ip_address=request.client.host if request.client else None,
                                    user_agent=request.headers.get("user-agent"))
    await db.commit()
    return inquiry


@router.get("", response_model=list[ContactResponse])
async def list_inquiries(
    _current_user: User = Depends(require_role(UserRole.ADMIN)),
    service: ContactService = Depends(get_contact_service),
) -> list[ContactInquiry]:
    return await service.list_inquiries()


@router.patch("/{inquiry_id}", response_model=ContactResponse)
async def update_inquiry_status(
    inquiry_id: uuid.UUID,
    data: ContactStatusUpdate,
    db: AsyncSession = Depends(get_db),
    _current_user: User = Depends(require_role(UserRole.ADMIN)),
    service: ContactService = Depends(get_contact_service),
) -> ContactInquiry:
    inquiry = await service.update_status(inquiry_id, data)
    await db.commit()
    return inquiry

