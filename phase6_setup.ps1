# FlowMind AI - Phase 6 file setup (contact system)

$content = @'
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
    # rejected outright — rejecting tips off the bot that the honeypot exists.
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

'@
Set-Content -Path "backend\app\schemas\contact.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\schemas\contact.py"

$content = @'
"""ContactInquiryRepository — extends GlobalRepository (see repositories/base.py)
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

'@
Set-Content -Path "backend\app\repositories\contact.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\repositories\contact.py"

$content = @'
"""
EmailService — provider-agnostic SMTP sender.

Design decision: if SMTP isn't configured (no SMTP_HOST in .env), this does
NOT crash the contact form submission — the inquiry is still saved to the
database, which is the durable, important part. It logs a clear message
instead, the same "honest degradation" pattern used by the AI executors in
Phase 5: don't fake success, but don't block the core action on an optional
integration either. Once real SMTP credentials are added, email sending
activates with zero code changes — this is the exact upgrade path noted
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
            print(f"[EmailService] SMTP not configured — would have sent to {to}: {subject}")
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

'@
Set-Content -Path "backend\app\services\email_service.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\email_service.py"

$content = @'
"""
ContactService.

Honeypot handling: a submission with the honeypot field filled is still
saved (status=SPAM, honeypot_triggered=True) rather than silently dropped —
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
            f"New contact form submission on FlowMind AI\n\n"
            f"From: {inquiry.name} <{inquiry.email}>\n"
            f"Company: {inquiry.company or '-'}\n"
            f"Subject: {inquiry.subject}\n\n"
            f"Message:\n{inquiry.message}\n"
        )
        return self.email_service.send(self.notification_email, f"New inquiry: {inquiry.subject}", body)

    def _confirm_to_visitor(self, inquiry: ContactInquiry) -> bool:
        body = (
            f"Hi {inquiry.name},\n\n"
            f"Thanks for reaching out to FlowMind AI. We've received your message "
            f"and will get back to you shortly.\n\n"
            f"Your message:\n{inquiry.message}\n\n"
            f"— The FlowMind AI team"
        )
        return self.email_service.send(inquiry.email, "We received your message — FlowMind AI", body)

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

'@
Set-Content -Path "backend\app\services\contact_service.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\services\contact_service.py"

$content = @'
"""
Contact endpoints.

POST /contact is deliberately the only unauthenticated write endpoint in
the whole API — every other POST/PATCH/DELETE requires a logged-in user.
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
@limiter.limit("5/hour")  # public, unauthenticated write endpoint — the one route that most needs IP throttling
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

'@
Set-Content -Path "backend\app\api\v1\endpoints\contact.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\endpoints\contact.py"

$content = @'
"""
v1 API router — aggregates every endpoint module under one prefix.

Why a dedicated aggregator instead of including each endpoint router
directly in main.py: as Phase 4/5 add workflows, templates, executions,
contact, etc., main.py should not grow a new `app.include_router(...)` line
per feature. This file is the one place that lists "what exists in the API
today" — main.py just mounts this one router once.
"""

from fastapi import APIRouter

from app.api.v1.endpoints import auth, contact, executions, organization, templates, workflows

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(organization.router)
api_router.include_router(templates.router)
api_router.include_router(workflows.router)
api_router.include_router(executions.router)
api_router.include_router(contact.router)

'@
Set-Content -Path "backend\app\api\v1\router.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\api\v1\router.py"

$content = @'
"""
FastAPI application entrypoint.

Design decision: domain exceptions (core/exceptions.py) are translated to
HTTP responses in exactly one place — these handlers — rather than every
route catching and re-raising as HTTPException. This keeps that
web-framework-specific translation out of the service layer entirely (see
services/auth_service.py docstring) and guarantees consistent error response
shape across every endpoint in the app, present and future.
"""

from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from slowapi import Limiter, _rate_limit_exceeded_handler
from slowapi.errors import RateLimitExceeded
from slowapi.util import get_remote_address

from app.core.config import get_settings
from app.core.exceptions import (
    AppError,
    AuthenticationError,
    AuthorizationError,
    ConfigurationError,
    ConflictError,
    NotFoundError,
    ValidationError,
)

settings = get_settings()

# Rate limiter keyed by client IP, applied selectively via @limiter.limit(...) on
# individual routes (currently just the public contact form) rather than globally.
# Authenticated routes already require a valid JWT — a much stronger gate than
# IP throttling — so blanket rate limiting there would add overhead without a
# meaningful security gain. It matters most on the one write endpoint that has
# no auth at all.
limiter = Limiter(key_func=get_remote_address)

app = FastAPI(
    title=settings.PROJECT_NAME,
    version="0.1.0",
    openapi_url=f"{settings.API_V1_PREFIX}/openapi.json",
    docs_url=f"{settings.API_V1_PREFIX}/docs",
)
app.state.limiter = limiter
app.add_exception_handler(RateLimitExceeded, _rate_limit_exceeded_handler)

if settings.cors_origins_list:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins_list,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

_ERROR_STATUS_MAP: dict[type[AppError], int] = {
    AuthenticationError: status.HTTP_401_UNAUTHORIZED,
    AuthorizationError: status.HTTP_403_FORBIDDEN,
    NotFoundError: status.HTTP_404_NOT_FOUND,
    ConflictError: status.HTTP_409_CONFLICT,
    ValidationError: status.HTTP_422_UNPROCESSABLE_ENTITY,
    ConfigurationError: status.HTTP_424_FAILED_DEPENDENCY,
}


@app.exception_handler(AppError)
async def app_error_handler(request: Request, exc: AppError) -> JSONResponse:
    status_code = _ERROR_STATUS_MAP.get(type(exc), status.HTTP_500_INTERNAL_SERVER_ERROR)
    return JSONResponse(status_code=status_code, content={"detail": str(exc)})


@app.get("/health", tags=["health"])
async def health_check() -> dict[str, str]:
    return {"status": "ok"}


from app.api.v1.router import api_router  # noqa: E402 — imported after `app` exists to avoid circular import risk

app.include_router(api_router, prefix=settings.API_V1_PREFIX)

'@
Set-Content -Path "backend\app\main.py" -Value $content -Encoding utf8
Write-Host "Created: backend\app\main.py"


New-Item -ItemType Directory -Path frontend -Force | Out-Null
$content = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>FlowMind AI</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&family=JetBrains+Mono:wght@400;500&display=swap" rel="stylesheet">
<style>
:root{
  --bg-void:#07080D; --bg-panel:rgba(255,255,255,0.045); --bg-panel-2:rgba(255,255,255,0.08);
  --border-glass:rgba(255,255,255,0.10); --blue:#5E8FFF; --purple:#9B6DFF;
  --text-1:#F5F6FA; --text-2:#9399AC; --text-3:#5A6072;
  --success:#3DD68C; --warning:#F5B942; --danger:#F26D6D; --radius:14px;
}
*{margin:0;padding:0;box-sizing:border-box;}
body{background:var(--bg-void); color:var(--text-1); font-family:'Inter',sans-serif; min-height:100vh;}
.mono{font-family:'JetBrains Mono',monospace;}
button{font-family:inherit; cursor:pointer; border:none;}
input,select,textarea{font-family:inherit;}
a{color:inherit; text-decoration:none;}
.hidden{display:none !important;}

/* API CONFIG BAR */
#api-config{background:#12151F; border-bottom:1px solid var(--border-glass); padding:8px 20px; display:flex; align-items:center; gap:10px; font-size:12px;}
#api-config input{background:var(--bg-panel); border:1px solid var(--border-glass); color:var(--text-1); padding:6px 10px; border-radius:6px; width:260px;}
#api-status{width:8px; height:8px; border-radius:50%; background:var(--text-3);}
#api-status.ok{background:var(--success);}
#api-status.bad{background:var(--danger);}

/* AUTH SCREENS */
.auth-wrap{min-height:calc(100vh - 40px); display:flex; align-items:center; justify-content:center; padding:40px 20px;}
.auth-card{width:100%; max-width:380px; background:var(--bg-panel); border:1px solid var(--border-glass); border-radius:20px; padding:36px;}
.logo{display:flex; align-items:center; gap:9px; font-weight:700; font-size:16px; justify-content:center; margin-bottom:28px;}
.logo .mark{width:22px; height:22px; border-radius:6px; background:linear-gradient(135deg,var(--blue),var(--purple));}
.auth-card h2{font-size:20px; font-weight:700; text-align:center; margin-bottom:6px;}
.auth-sub{text-align:center; font-size:13px; color:var(--text-2); margin-bottom:24px;}
.field{margin-bottom:14px;}
.field label{display:block; font-size:12px; color:var(--text-2); margin-bottom:6px;}
.field input{width:100%; background:var(--bg-panel-2); border:1px solid var(--border-glass); border-radius:9px; padding:11px 13px; font-size:13.5px; color:var(--text-1);}
.btn{font-size:13.5px; font-weight:600; padding:11px; border-radius:9px; text-align:center; display:block; width:100%;}
.btn-primary{background:linear-gradient(135deg,var(--blue),var(--purple)); color:#fff; margin-top:6px;}
.btn-ghost{background:var(--bg-panel-2); border:1px solid var(--border-glass); color:var(--text-1);}
.switch-link{text-align:center; font-size:13px; color:var(--text-2); margin-top:18px;}
.switch-link a{color:var(--blue); font-weight:600;}
.error-box{background:rgba(242,109,109,0.1); border:1px solid rgba(242,109,109,0.3); color:var(--danger); font-size:12.5px; padding:10px 13px; border-radius:8px; margin-bottom:14px;}

/* APP SHELL */
#app{display:none; grid-template-columns:220px 1fr; min-height:calc(100vh - 40px);}
#app.active{display:grid;}
.sidebar{background:#0B0D14; border-right:1px solid var(--border-glass); padding:20px 14px; display:flex; flex-direction:column;}
.sidebar .logo{justify-content:flex-start; margin-bottom:26px; padding:0 6px;}
.nav-item{display:flex; align-items:center; gap:10px; padding:10px 12px; border-radius:8px; font-size:13.5px; color:var(--text-2); cursor:pointer; margin-bottom:2px; background:none; width:100%; text-align:left;}
.nav-item.active{background:var(--bg-panel-2); color:var(--text-1);}
.nav-item:hover{color:var(--text-1);}
.sidebar-footer{margin-top:auto; padding-top:14px; border-top:1px solid var(--border-glass);}
.sidebar-footer .who{font-size:12.5px; font-weight:600;}
.sidebar-footer .role{font-size:11px; color:var(--text-3); text-transform:capitalize;}
.logout-btn{margin-top:10px; font-size:12px; color:var(--danger); background:none; padding:0;}

.main{padding:28px 32px; overflow-y:auto;}
.page-head{display:flex; justify-content:space-between; align-items:center; margin-bottom:24px;}
.page-head h1{font-size:19px; font-weight:700;}

.grid{display:grid; gap:16px;}
.metrics-grid{grid-template-columns:repeat(4,1fr); margin-bottom:24px;}
.metric-card{background:var(--bg-panel); border:1px solid var(--border-glass); border-radius:var(--radius); padding:18px;}
.metric-card .l{font-size:12px; color:var(--text-2); margin-bottom:8px;}
.metric-card .v{font-size:24px; font-weight:700;}

.templates-grid{grid-template-columns:repeat(3,1fr);}
.card{background:var(--bg-panel); border:1px solid var(--border-glass); border-radius:var(--radius); padding:20px; transition:.15s;}
.card:hover{border-color:var(--border-glass); transform:translateY(-2px);}
.tpl-tag{display:inline-block; font-size:10.5px; font-weight:700; color:var(--blue); background:rgba(94,143,255,0.12); padding:3px 9px; border-radius:6px; margin-bottom:12px;}
.card h4{font-size:14.5px; font-weight:700; margin-bottom:8px;}
.card p{font-size:12px; color:var(--text-2); line-height:1.55; margin-bottom:14px;}
.card-btn{font-size:12px; font-weight:700; color:var(--text-1); background:var(--bg-panel-2); border:1px solid var(--border-glass); padding:7px 13px; border-radius:7px;}

table{width:100%; border-collapse:collapse; background:var(--bg-panel); border:1px solid var(--border-glass); border-radius:var(--radius); overflow:hidden;}
th{text-align:left; font-size:11px; text-transform:uppercase; color:var(--text-3); font-weight:600; padding:12px 16px; border-bottom:1px solid var(--border-glass);}
td{padding:12px 16px; font-size:13px; border-bottom:1px solid var(--border-glass); color:var(--text-2);}
tr:last-child td{border-bottom:none;}
td.primary{color:var(--text-1); font-weight:500;}
.status-pill{font-size:11px; font-weight:700; padding:3px 9px; border-radius:6px; display:inline-block;}
.status-pill.success{color:var(--success); background:rgba(61,214,140,0.12);}
.status-pill.pending,.status-pill.running{color:var(--blue); background:rgba(94,143,255,0.12);}
.status-pill.failed{color:var(--danger); background:rgba(242,109,109,0.12);}
.status-pill.draft{color:var(--text-2); background:var(--bg-panel-2);}
.status-pill.active{color:var(--success); background:rgba(61,214,140,0.12);}

.row-btn{font-size:11.5px; font-weight:700; color:var(--blue); background:none; padding:0;}
.empty-state{text-align:center; padding:60px 20px; color:var(--text-2); font-size:13px;}

.modal-overlay{position:fixed; inset:0; background:rgba(0,0,0,0.6); display:flex; align-items:center; justify-content:center; z-index:100;}
.modal{background:#12151F; border:1px solid var(--border-glass); border-radius:16px; padding:26px; width:100%; max-width:420px;}
.modal h3{font-size:16px; font-weight:700; margin-bottom:16px;}
.log-line{font-size:12px; padding:8px 0; border-bottom:1px solid var(--border-glass); display:flex; justify-content:space-between; gap:10px;}
.log-line:last-child{border-bottom:none;}
.log-line .lt{color:var(--text-1); font-weight:600;}
.log-line .ld{color:var(--text-2); font-size:11px;}
.toast{position:fixed; bottom:24px; right:24px; background:#12151F; border:1px solid var(--border-glass); border-radius:10px; padding:13px 18px; font-size:13px; z-index:200; box-shadow:0 10px 30px rgba(0,0,0,0.4);}
.toast.error{border-color:rgba(242,109,109,0.4); color:var(--danger);}
.toast.success{border-color:rgba(61,214,140,0.4); color:var(--success);}
.spinner{display:inline-block; width:14px; height:14px; border:2px solid var(--border-glass); border-top-color:var(--blue); border-radius:50%; animation:spin .6s linear infinite;}
@keyframes spin{to{transform:rotate(360deg);}}
</style>
</head>
<body>

<div id="api-config">
  <span id="api-status"></span>
  API base: <input id="api-base" value="http://127.0.0.1:8000/api/v1">
  <button class="row-btn" onclick="checkHealth()">Check connection</button>
  <span id="api-msg" style="color:var(--text-3);"></span>
</div>

<!-- AUTH -->
<div id="auth-screen" class="auth-wrap">
  <div class="auth-card">
    <div class="logo"><span class="mark"></span>FlowMind AI</div>

    <div id="login-form">
      <h2>Welcome back</h2>
      <p class="auth-sub">Log in to your workspace</p>
      <div id="login-error"></div>
      <div class="field"><label>Email</label><input type="email" id="login-email" placeholder="you@company.com"></div>
      <div class="field"><label>Password</label><input type="password" id="login-password" placeholder="••••••••"></div>
      <button class="btn btn-primary" onclick="doLogin()">Log in</button>
      <p class="switch-link">Don't have an account? <a onclick="showRegister()">Sign up</a></p>
    </div>

    <div id="register-form" class="hidden">
      <h2>Create your workspace</h2>
      <p class="auth-sub">Start automating in under 2 minutes</p>
      <div id="register-error"></div>
      <div class="field"><label>Full name</label><input type="text" id="reg-name" placeholder="Jane Doe"></div>
      <div class="field"><label>Organization name</label><input type="text" id="reg-org" placeholder="Acme Corp"></div>
      <div class="field"><label>Email</label><input type="email" id="reg-email" placeholder="you@company.com"></div>
      <div class="field"><label>Password</label><input type="password" id="reg-password" placeholder="At least 8 characters"></div>
      <button class="btn btn-primary" onclick="doRegister()">Create account</button>
      <p class="switch-link">Already have an account? <a onclick="showLogin()">Log in</a></p>
    </div>
  </div>
</div>

<!-- APP -->
<div id="app">
  <div class="sidebar">
    <div class="logo"><span class="mark"></span>FlowMind AI</div>
    <button class="nav-item active" data-page="dashboard" onclick="navigate('dashboard')">▦ Dashboard</button>
    <button class="nav-item" data-page="templates" onclick="navigate('templates')">▤ Templates</button>
    <button class="nav-item" data-page="workflows" onclick="navigate('workflows')">⌘ Workflows</button>
    <button class="nav-item" data-page="team" onclick="navigate('team')">👥 Team</button>
    <button class="nav-item" data-page="inquiries" onclick="navigate('inquiries')">✉ Inquiries</button>
    <div class="sidebar-footer">
      <div class="who" id="who-name">—</div>
      <div class="role" id="who-role">—</div>
      <button class="logout-btn" onclick="logout()">Log out</button>
    </div>
  </div>

  <div class="main">
    <!-- DASHBOARD -->
    <div id="page-dashboard">
      <div class="page-head"><h1>Dashboard</h1></div>
      <div class="grid metrics-grid">
        <div class="metric-card"><div class="l">Active workflows</div><div class="v" id="m-workflows">—</div></div>
        <div class="metric-card"><div class="l">Total executions</div><div class="v" id="m-executions">—</div></div>
        <div class="metric-card"><div class="l">Success rate</div><div class="v" id="m-success">—</div></div>
        <div class="metric-card"><div class="l">Team members</div><div class="v" id="m-team">—</div></div>
      </div>
      <h3 style="font-size:14px; margin-bottom:12px;">Recent workflows</h3>
      <div id="dashboard-workflows"><div class="empty-state">Loading…</div></div>
    </div>

    <!-- TEMPLATES -->
    <div id="page-templates" class="hidden">
      <div class="page-head"><h1>Templates</h1></div>
      <div class="grid templates-grid" id="templates-grid"><div class="empty-state">Loading…</div></div>
    </div>

    <!-- WORKFLOWS -->
    <div id="page-workflows" class="hidden">
      <div class="page-head"><h1>Workflows</h1></div>
      <div id="workflows-table"><div class="empty-state">Loading…</div></div>
    </div>

    <!-- TEAM -->
    <div id="page-team" class="hidden">
      <div class="page-head"><h1>Team</h1>
        <button class="card-btn" onclick="showInviteModal()">+ Invite member</button>
      </div>
      <div id="team-table"><div class="empty-state">Loading…</div></div>
    </div>

    <!-- INQUIRIES -->
    <div id="page-inquiries" class="hidden">
      <div class="page-head"><h1>Contact Inquiries</h1>
        <span style="font-size:12px; color:var(--text-2);">Visitors reach you via <span class="mono">frontend/contact.html</span> — no account needed on their end.</span>
      </div>
      <div id="inquiries-table"><div class="empty-state">Loading…</div></div>
    </div>
  </div>
</div>

<div id="modal-root"></div>
<div id="toast-root"></div>

<script>
// ============ STATE & CONFIG ============
let state = {
  token: localStorage.getItem('fm_token') || null,
  user: JSON.parse(localStorage.getItem('fm_user') || 'null'),
  templates: [],
  workflows: [],
};

function apiBase(){ return document.getElementById('api-base').value.replace(/\/$/, ''); }

async function api(path, options = {}) {
  const headers = { 'Content-Type': 'application/json', ...(options.headers || {}) };
  if (state.token) headers['Authorization'] = 'Bearer ' + state.token;
  const res = await fetch(apiBase() + path, { ...options, headers });
  let data = null;
  try { data = await res.json(); } catch (e) {}
  if (!res.ok) {
    const msg = data && data.detail ? (typeof data.detail === 'string' ? data.detail : JSON.stringify(data.detail)) : 'Request failed (' + res.status + ')';
    throw new Error(msg);
  }
  return data;
}

async function checkHealth() {
  const dot = document.getElementById('api-status');
  const msg = document.getElementById('api-msg');
  try {
    const base = apiBase().replace('/api/v1', '');
    const res = await fetch(base + '/health');
    if (res.ok) { dot.className = 'ok'; msg.textContent = 'Connected'; }
    else { dot.className = 'bad'; msg.textContent = 'Server responded with error'; }
  } catch (e) {
    dot.className = 'bad';
    msg.textContent = 'Cannot reach API — is uvicorn running?';
  }
}

function toast(message, type = 'success') {
  const root = document.getElementById('toast-root');
  const el = document.createElement('div');
  el.className = 'toast ' + type;
  el.textContent = message;
  root.appendChild(el);
  setTimeout(() => el.remove(), 4000);
}

// ============ AUTH ============
function showLogin(){ document.getElementById('login-form').classList.remove('hidden'); document.getElementById('register-form').classList.add('hidden'); }
function showRegister(){ document.getElementById('register-form').classList.remove('hidden'); document.getElementById('login-form').classList.add('hidden'); }

async function doLogin() {
  const errBox = document.getElementById('login-error');
  errBox.innerHTML = '';
  const email = document.getElementById('login-email').value;
  const password = document.getElementById('login-password').value;
  try {
    const tokens = await api('/auth/login', { method: 'POST', body: JSON.stringify({ email, password }) });
    state.token = tokens.access_token;
    localStorage.setItem('fm_token', state.token);
    const me = await api('/auth/me');
    state.user = me;
    localStorage.setItem('fm_user', JSON.stringify(me));
    enterApp();
  } catch (e) {
    errBox.innerHTML = '<div class="error-box">' + e.message + '</div>';
  }
}

async function doRegister() {
  const errBox = document.getElementById('register-error');
  errBox.innerHTML = '';
  const full_name = document.getElementById('reg-name').value;
  const organization_name = document.getElementById('reg-org').value;
  const email = document.getElementById('reg-email').value;
  const password = document.getElementById('reg-password').value;
  try {
    await api('/auth/register', { method: 'POST', body: JSON.stringify({ full_name, organization_name, email, password }) });
    document.getElementById('login-email').value = email;
    document.getElementById('login-password').value = password;
    showLogin();
    toast('Account created — logging you in…');
    await doLogin();
  } catch (e) {
    errBox.innerHTML = '<div class="error-box">' + e.message + '</div>';
  }
}

function logout() {
  state.token = null; state.user = null;
  localStorage.removeItem('fm_token'); localStorage.removeItem('fm_user');
  document.getElementById('app').classList.remove('active');
  document.getElementById('auth-screen').classList.remove('hidden');
}

function enterApp() {
  document.getElementById('auth-screen').classList.add('hidden');
  document.getElementById('app').classList.add('active');
  document.getElementById('who-name').textContent = state.user.full_name;
  document.getElementById('who-role').textContent = state.user.role;
  loadDashboard();
}

// ============ NAVIGATION ============
function navigate(page) {
  document.querySelectorAll('.nav-item').forEach(n => n.classList.toggle('active', n.dataset.page === page));
  ['dashboard','templates','workflows','team','inquiries'].forEach(p => {
    document.getElementById('page-' + p).classList.toggle('hidden', p !== page);
  });
  if (page === 'dashboard') loadDashboard();
  if (page === 'templates') loadTemplates();
  if (page === 'workflows') loadWorkflows();
  if (page === 'team') loadTeam();
  if (page === 'inquiries') loadInquiries();
}

// ============ DASHBOARD ============
async function loadDashboard() {
  try {
    const [workflows, templates, members] = await Promise.all([
      api('/workflows'), api('/templates'), api('/organizations/members'),
    ]);
    state.workflows = workflows;
    document.getElementById('m-workflows').textContent = workflows.length;
    document.getElementById('m-team').textContent = members.length;

    let totalExec = 0, successCount = 0;
    for (const wf of workflows.slice(0, 5)) {
      try {
        const execs = await api(`/workflows/${wf.id}/executions`);
        totalExec += execs.length;
        successCount += execs.filter(e => e.status === 'success').length;
      } catch (e) {}
    }
    document.getElementById('m-executions').textContent = totalExec;
    document.getElementById('m-success').textContent = totalExec ? Math.round(successCount / totalExec * 100) + '%' : '—';

    const container = document.getElementById('dashboard-workflows');
    if (workflows.length === 0) {
      container.innerHTML = '<div class="empty-state">No workflows yet. Head to Templates to create your first one.</div>';
    } else {
      container.innerHTML = renderWorkflowTable(workflows.slice(0, 5));
    }
  } catch (e) {
    toast(e.message, 'error');
  }
}

// ============ TEMPLATES ============
async function loadTemplates() {
  try {
    const templates = await api('/templates');
    state.templates = templates;
    const grid = document.getElementById('templates-grid');
    grid.innerHTML = templates.map(t => `
      <div class="card">
        <span class="tpl-tag">${t.category.replace('_',' ')}</span>
        <h4>${t.name}</h4>
        <p>${t.description}</p>
        <button class="card-btn" onclick="createFromTemplate('${t.id}', '${t.name.replace(/'/g, "\\'")}')">Use template →</button>
      </div>
    `).join('');
  } catch (e) {
    toast(e.message, 'error');
  }
}

async function createFromTemplate(templateId, templateName) {
  try {
    const workflow = await api('/workflows', {
      method: 'POST',
      body: JSON.stringify({ name: templateName + ' — ' + new Date().toLocaleDateString(), template_id: templateId }),
    });
    toast('Workflow created: ' + workflow.name);
    navigate('workflows');
  } catch (e) {
    toast(e.message, 'error');
  }
}

// ============ WORKFLOWS ============
function renderWorkflowTable(workflows) {
  return `<table><thead><tr><th>Name</th><th>Status</th><th>Created</th><th></th></tr></thead><tbody>
    ${workflows.map(w => `
      <tr>
        <td class="primary">${w.name}</td>
        <td><span class="status-pill ${w.status}">${w.status}</span></td>
        <td>${new Date(w.created_at).toLocaleDateString()}</td>
        <td><button class="row-btn" onclick="triggerExecution('${w.id}')">▶ Run</button>
            &nbsp;&nbsp;<button class="row-btn" onclick="viewExecutions('${w.id}', '${w.name.replace(/'/g, "\\'")}')">Logs</button></td>
      </tr>
    `).join('')}
  </tbody></table>`;
}

async function loadWorkflows() {
  try {
    const workflows = await api('/workflows');
    state.workflows = workflows;
    const container = document.getElementById('workflows-table');
    container.innerHTML = workflows.length === 0
      ? '<div class="empty-state">No workflows yet.</div>'
      : renderWorkflowTable(workflows);
  } catch (e) {
    toast(e.message, 'error');
  }
}

async function triggerExecution(workflowId) {
  try {
    const exec = await api(`/workflows/${workflowId}/executions`, { method: 'POST', body: JSON.stringify({ trigger_payload: {} }) });
    toast('Execution started — polling for result…');
    pollExecution(workflowId, exec.id);
  } catch (e) {
    toast(e.message, 'error');
  }
}

async function pollExecution(workflowId, executionId, attempts = 0) {
  if (attempts > 15) { toast('Still running — check Logs manually', 'error'); return; }
  try {
    const result = await api(`/workflows/${workflowId}/executions/${executionId}`);
    if (result.status === 'pending' || result.status === 'running') {
      setTimeout(() => pollExecution(workflowId, executionId, attempts + 1), 1500);
    } else if (result.status === 'success') {
      toast('Execution completed successfully ✓', 'success');
      loadWorkflows();
    } else {
      toast('Execution failed: ' + (result.error_message || 'unknown error'), 'error');
      loadWorkflows();
    }
  } catch (e) {
    toast(e.message, 'error');
  }
}

async function viewExecutions(workflowId, workflowName) {
  const root = document.getElementById('modal-root');
  root.innerHTML = `<div class="modal-overlay" onclick="if(event.target===this) closeModal()">
    <div class="modal"><h3>${workflowName} — Execution history</h3><div id="modal-body"><span class="spinner"></span> Loading…</div>
    <button class="btn btn-ghost" style="margin-top:16px;" onclick="closeModal()">Close</button></div></div>`;
  try {
    const execs = await api(`/workflows/${workflowId}/executions`);
    const body = document.getElementById('modal-body');
    if (execs.length === 0) { body.innerHTML = '<div class="empty-state">No executions yet.</div>'; return; }
    body.innerHTML = execs.map(e => `
      <div class="log-line">
        <span class="lt">${e.status.toUpperCase()} ${e.duration_ms != null ? '· ' + e.duration_ms + 'ms' : ''}</span>
        <span class="ld">${new Date(e.created_at).toLocaleTimeString()}</span>
      </div>
      ${e.error_message ? `<div style="font-size:11px; color:var(--danger); padding:4px 0 8px;">${e.error_message}</div>` : ''}
    `).join('');
  } catch (e) {
    document.getElementById('modal-body').innerHTML = '<div class="error-box">' + e.message + '</div>';
  }
}

function closeModal(){ document.getElementById('modal-root').innerHTML = ''; }

// ============ TEAM ============
async function loadTeam() {
  try {
    const members = await api('/organizations/members');
    const container = document.getElementById('team-table');
    container.innerHTML = `<table><thead><tr><th>Name</th><th>Email</th><th>Role</th><th>Status</th></tr></thead><tbody>
      ${members.map(m => `
        <tr>
          <td class="primary">${m.full_name}</td>
          <td>${m.email}</td>
          <td class="mono" style="text-transform:uppercase; font-size:11px;">${m.role}</td>
          <td><span class="status-pill ${m.is_active ? 'success' : 'failed'}">${m.is_active ? 'active' : 'deactivated'}</span></td>
        </tr>
      `).join('')}
    </tbody></table>`;
  } catch (e) {
    toast(e.message, 'error');
  }
}

function showInviteModal() {
  const root = document.getElementById('modal-root');
  root.innerHTML = `<div class="modal-overlay" onclick="if(event.target===this) closeModal()">
    <div class="modal"><h3>Invite team member</h3>
      <div class="field"><label>Full name</label><input id="inv-name" placeholder="Jane Doe"></div>
      <div class="field"><label>Email</label><input id="inv-email" type="email" placeholder="jane@company.com"></div>
      <div class="field"><label>Temporary password</label><input id="inv-pass" type="password" placeholder="At least 8 characters"></div>
      <div class="field"><label>Role</label>
        <select id="inv-role" style="width:100%; background:var(--bg-panel-2); border:1px solid var(--border-glass); color:var(--text-1); padding:11px; border-radius:9px;">
          <option value="employee">Employee</option><option value="manager">Manager</option><option value="viewer">Viewer</option><option value="admin">Admin</option>
        </select>
      </div>
      <button class="btn btn-primary" onclick="doInvite()">Send invite</button>
      <button class="btn btn-ghost" style="margin-top:8px;" onclick="closeModal()">Cancel</button>
    </div></div>`;
}

async function doInvite() {
  try {
    await api('/organizations/members', {
      method: 'POST',
      body: JSON.stringify({
        full_name: document.getElementById('inv-name').value,
        email: document.getElementById('inv-email').value,
        temporary_password: document.getElementById('inv-pass').value,
        role: document.getElementById('inv-role').value,
      }),
    });
    toast('Team member invited');
    closeModal();
    loadTeam();
  } catch (e) {
    toast(e.message, 'error');
  }
}

// ============ INQUIRIES ============
async function loadInquiries() {
  try {
    const inquiries = await api('/contact');
    const container = document.getElementById('inquiries-table');
    if (inquiries.length === 0) {
      container.innerHTML = '<div class="empty-state">No inquiries yet — share frontend/contact.html to start receiving them.</div>';
      return;
    }
    container.innerHTML = `<table><thead><tr><th>From</th><th>Subject</th><th>Status</th><th>Received</th><th></th></tr></thead><tbody>
      ${inquiries.map(i => `
        <tr>
          <td class="primary">${i.name}<br><span style="color:var(--text-3); font-size:11px;">${i.email}${i.company ? ' · ' + i.company : ''}</span></td>
          <td>${i.subject}<br><span style="color:var(--text-3); font-size:11px;">${i.message.slice(0, 60)}${i.message.length > 60 ? '…' : ''}</span></td>
          <td><span class="status-pill ${i.status === 'new' ? 'pending' : i.status === 'resolved' ? 'success' : i.status === 'spam' ? 'failed' : 'draft'}">${i.status}</span></td>
          <td>${new Date(i.created_at).toLocaleDateString()}</td>
          <td>
            ${i.status !== 'resolved' ? `<button class="row-btn" onclick="updateInquiryStatus('${i.id}', 'resolved')">Mark resolved</button>` : ''}
            ${i.status === 'new' ? `<button class="row-btn" style="margin-left:10px;" onclick="updateInquiryStatus('${i.id}', 'in_progress')">In progress</button>` : ''}
          </td>
        </tr>
      `).join('')}
    </tbody></table>`;
  } catch (e) {
    toast(e.message, 'error');
  }
}

async function updateInquiryStatus(id, status) {
  try {
    await api(`/contact/${id}`, { method: 'PATCH', body: JSON.stringify({ status }) });
    toast('Inquiry updated');
    loadInquiries();
  } catch (e) {
    toast(e.message, 'error');
  }
}

// ============ INIT ============
checkHealth();
if (state.token && state.user) enterApp();
</script>
</body>
</html>

'@
Set-Content -Path "frontend\app.html" -Value $content -Encoding utf8
Write-Host "Created: frontend\app.html"

$content = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Contact FlowMind AI</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<style>
:root{
  --bg-void:#07080D; --bg-panel:rgba(255,255,255,0.045); --bg-panel-2:rgba(255,255,255,0.08);
  --border-glass:rgba(255,255,255,0.10); --blue:#5E8FFF; --purple:#9B6DFF;
  --text-1:#F5F6FA; --text-2:#9399AC; --success:#3DD68C; --danger:#F26D6D;
}
*{margin:0;padding:0;box-sizing:border-box;}
body{background:var(--bg-void); color:var(--text-1); font-family:'Inter',sans-serif; min-height:100vh; display:flex; align-items:center; justify-content:center; padding:40px 20px;}
input,textarea{font-family:inherit;}
.card{width:100%; max-width:480px; background:var(--bg-panel); border:1px solid var(--border-glass); border-radius:20px; padding:40px;}
.logo{display:flex; align-items:center; gap:9px; font-weight:700; font-size:16px; justify-content:center; margin-bottom:22px;}
.logo .mark{width:22px; height:22px; border-radius:6px; background:linear-gradient(135deg,var(--blue),var(--purple));}
h2{font-size:21px; font-weight:700; text-align:center; margin-bottom:8px;}
.sub{text-align:center; font-size:13.5px; color:var(--text-2); margin-bottom:26px;}
.field{margin-bottom:14px;}
.field label{display:block; font-size:12px; color:var(--text-2); margin-bottom:6px;}
.field input, .field textarea{width:100%; background:var(--bg-panel-2); border:1px solid var(--border-glass); border-radius:9px; padding:11px 13px; font-size:13.5px; color:var(--text-1);}
.field textarea{resize:vertical; min-height:90px;}
/* honeypot: hidden from real visitors via CSS, not display:none (some bots skip those) */
.hp-field{position:absolute; left:-9999px; top:-9999px; opacity:0;}
.btn{width:100%; font-size:13.5px; font-weight:600; padding:12px; border-radius:9px; background:linear-gradient(135deg,var(--blue),var(--purple)); color:#fff; border:none; cursor:pointer; margin-top:6px;}
.btn:disabled{opacity:0.6; cursor:not-allowed;}
.msg{font-size:12.5px; padding:11px 14px; border-radius:9px; margin-bottom:16px; display:none;}
.msg.success{background:rgba(61,214,140,0.1); border:1px solid rgba(61,214,140,0.3); color:var(--success); display:block;}
.msg.error{background:rgba(242,109,109,0.1); border:1px solid rgba(242,109,109,0.3); color:var(--danger); display:block;}
</style>
</head>
<body>
<div class="card">
  <div class="logo"><span class="mark"></span>FlowMind AI</div>
  <h2>Get in touch</h2>
  <p class="sub">Tell us about your workflow and we'll get back to you.</p>
  <div id="msg" class="msg"></div>
  <form id="contact-form">
    <div class="field"><label>Your name</label><input id="c-name" required></div>
    <div class="field"><label>Email</label><input id="c-email" type="email" required></div>
    <div class="field"><label>Company (optional)</label><input id="c-company"></div>
    <div class="field"><label>Subject</label><input id="c-subject" required></div>
    <div class="field"><label>Message</label><textarea id="c-message" required></textarea></div>
    <div class="field hp-field"><label>Website</label><input id="c-website" tabindex="-1" autocomplete="off"></div>
    <button class="btn" id="submit-btn" type="submit">Send message</button>
  </form>
</div>
<script>
const API_BASE = 'http://127.0.0.1:8000/api/v1';
document.getElementById('contact-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const btn = document.getElementById('submit-btn');
  const msg = document.getElementById('msg');
  btn.disabled = true; btn.textContent = 'Sending…';
  msg.className = 'msg';

  const payload = {
    name: document.getElementById('c-name').value,
    email: document.getElementById('c-email').value,
    company: document.getElementById('c-company').value || null,
    subject: document.getElementById('c-subject').value,
    message: document.getElementById('c-message').value,
    website: document.getElementById('c-website').value,
  };

  try {
    const res = await fetch(API_BASE + '/contact', {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload),
    });
    const data = await res.json();
    if (!res.ok) throw new Error(data.detail || 'Something went wrong');
    msg.className = 'msg success';
    msg.textContent = "Thanks — we've received your message and will be in touch shortly.";
    document.getElementById('contact-form').reset();
  } catch (err) {
    msg.className = 'msg error';
    msg.textContent = err.message;
  } finally {
    btn.disabled = false; btn.textContent = 'Send message';
  }
});
</script>
</body>
</html>

'@
Set-Content -Path "frontend\contact.html" -Value $content -Encoding utf8
Write-Host "Created: frontend\contact.html"

