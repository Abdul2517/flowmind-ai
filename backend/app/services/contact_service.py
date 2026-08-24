"""
ContactService.

Honeypot handling: a submission with the honeypot field filled is still
saved (status=SPAM, honeypot_triggered=True) rather than silently dropped â€”
this keeps a real record for review in case the honeypot ever produces a
false positive, instead of losing a genuine inquiry with no trace.
"""

from app.core.exceptions import NotFoundError
from app.models.contact import ContactInquiry, InquiryStatus
from app.repositories.contact import ContactInquiryRepository
from app.schemas.contact import ContactCreate, ContactStatusUpdate
from app.services.email_service import EmailService
import uuid


class ContactService:
    def __init__(self, repo: ContactInquiryRepository, email_service: EmailService, notification_email: str):
        self.repo = repo
        self.email_service = email_service
        self.notification_email = notification_email

    async def submit(self, data: ContactCreate, ip_address: str | None, user_agent: str | None) -> ContactInquiry:
        is_spam = bool(data.website.strip())

        inquiry = ContactInquiry(
            name=data.name,
            email=data.email,
            company=data.company,
            subject=data.subject,
            message=data.message,
            status=InquiryStatus.SPAM if is_spam else InquiryStatus.NEW,
            honeypot_triggered=is_spam,
            ip_address=ip_address,
            user_agent=user_agent,
        )
        await self.repo.create(inquiry)

        if not is_spam:
            notification_sent = self._notify_admin(inquiry)
            confirmation_sent = self._confirm_to_visitor(inquiry)
            inquiry.notification_email_sent = notification_sent
            inquiry.confirmation_email_sent = confirmation_sent
            await self.repo.update(inquiry)

        return inquiry

    def _notify_admin(self, inquiry: ContactInquiry) -> bool:
        if not self.notification_email:
            return False
        body = (
            f"New contact form submission on AI Automation\n\n"
            f"From: {inquiry.name} <{inquiry.email}>\n"
            f"Company: {inquiry.company or '-'}\n"
            f"Subject: {inquiry.subject}\n\n"
            f"Message:\n{inquiry.message}\n"
        )
        return self.email_service.send(self.notification_email, f"New inquiry: {inquiry.subject}", body)

    def _confirm_to_visitor(self, inquiry: ContactInquiry) -> bool:
        body = (
            f"Hi {inquiry.name},\n\n"
            f"Thanks for reaching out to AI Automation. We've received your message "
            f"and will get back to you shortly.\n\n"
            f"Your message:\n{inquiry.message}\n\n"
            f"â€” The AI Automation team"
        )
        return self.email_service.send(inquiry.email, "We received your message â€” AI Automation", body)

    async def list_inquiries(self) -> list[ContactInquiry]:
        return await self.repo.list_all()

    async def update_status(self, inquiry_id: uuid.UUID, data: ContactStatusUpdate) -> ContactInquiry:
        inquiry = await self.repo.get_by_id(inquiry_id)
        if inquiry is None:
            raise NotFoundError(f"Inquiry '{inquiry_id}' not found.")
        inquiry.status = data.status
        if data.admin_notes is not None:
            inquiry.admin_notes = data.admin_notes
        return await self.repo.update(inquiry)

