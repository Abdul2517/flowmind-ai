"""
EmailService â€” provider-agnostic SMTP sender.

Design decision: if SMTP isn't configured (no SMTP_HOST in .env), this does
NOT crash the contact form submission â€” the inquiry is still saved to the
database, which is the durable, important part. It logs a clear message
instead, the same "honest degradation" pattern used by the AI executors in
Phase 5: don't fake success, but don't block the core action on an optional
integration either. Once real SMTP credentials are added, email sending
activates with zero code changes â€” this is the exact upgrade path noted
back in the Phase 2 .env.example comments.
"""

import smtplib
from email.mime.text import MIMEText

from app.core.config import Settings


class EmailService:
    def __init__(self, settings: Settings):
        self.settings = settings

    @property
    def is_configured(self) -> bool:
        return bool(self.settings.SMTP_HOST and self.settings.SMTP_USERNAME)

    def send(self, to: str, subject: str, body: str) -> bool:
        if not self.is_configured:
            print(f"[EmailService] SMTP not configured â€” would have sent to {to}: {subject}")
            return False

        msg = MIMEText(body)
        msg["Subject"] = subject
        msg["From"] = self.settings.SMTP_FROM_EMAIL
        msg["To"] = to

        try:
            with smtplib.SMTP(self.settings.SMTP_HOST, self.settings.SMTP_PORT) as server:
                if self.settings.SMTP_USE_TLS:
                    server.starttls()
                server.login(self.settings.SMTP_USERNAME, self.settings.SMTP_PASSWORD)
                server.send_message(msg)
            return True
        except Exception as exc:
            print(f"[EmailService] Failed to send to {to}: {exc}")
            return False

