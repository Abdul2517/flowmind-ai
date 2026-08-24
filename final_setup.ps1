# Final setup: contact system fixes + centralized config + real portfolio content

$content = @'
"""
Contact endpoints.

The POST route is the only public, unauthenticated write endpoint in
the whole API — every other POST/PATCH/DELETE requires a logged-in user.
That's why it's the one route with an IP-based rate limit on top of the
honeypot: no JWT gate means no cheap way to throttle by account.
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
from app.schemas.contact import ContactAdminResponse, ContactCreate, ContactResponse, ContactStatusUpdate
from app.services.contact_service import ContactService
from app.services.email_service import EmailService
from app.main import limiter

router = APIRouter(prefix="/contact", tags=["contact"])

_admin_only = require_role(UserRole.ADMIN)


def get_contact_service(db: AsyncSession = Depends(get_db)) -> ContactService:
    settings = get_settings()
    return ContactService(ContactInquiryRepository(db), EmailService(settings), settings.CONTACT_NOTIFICATION_EMAIL)


@router.post("", response_model=ContactResponse, status_code=status.HTTP_201_CREATED)
@limiter.limit("5/hour")
async def submit_contact_form(
    request: Request,
    data: ContactCreate,
    db: AsyncSession = Depends(get_db),
    service: ContactService = Depends(get_contact_service),
) -> ContactInquiry:
    ip_address = request.client.host if request.client else None
    user_agent = request.headers.get("user-agent")
    inquiry = await service.submit(data, ip_address=ip_address, user_agent=user_agent)
    await db.commit()
    return inquiry


@router.get("", response_model=list[ContactAdminResponse])
async def list_inquiries(
    _current_user: User = Depends(_admin_only),
    service: ContactService = Depends(get_contact_service),
) -> list[ContactInquiry]:
    return await service.list_all()


@router.patch("/{inquiry_id}", response_model=ContactAdminResponse)
async def update_inquiry_status(
    inquiry_id: uuid.UUID,
    data: ContactStatusUpdate,
    db: AsyncSession = Depends(get_db),
    _current_user: User = Depends(_admin_only),
    service: ContactService = Depends(get_contact_service),
) -> ContactInquiry:
    inquiry = await service.update_status(inquiry_id, data)
    await db.commit()
    return inquiry

'@
Set-Content -Path "backend\app\api\v1\endpoints\contact.py" -Value $content -Encoding utf8
Write-Host "Updated: backend\app\api\v1\endpoints\contact.py"

$content = @'
"""
ContactService — business logic for the public contact form.

Spam handling: if the honeypot field is filled, the inquiry is still saved
(status=SPAM) rather than silently rejected — rejecting outright would tip
off a bot's operator that the honeypot exists. No admin notification or
visitor confirmation email is sent for a spam submission.

Email is genuinely best-effort: if SMTP isn't configured, or a send fails,
the inquiry is still saved successfully. A contact form's primary job is
capturing the message; email notification is a convenience layer on top,
never the source of truth for whether a submission "worked."
"""

import uuid

from app.core.config import Settings
from app.core.exceptions import NotFoundError
from app.models.contact import ContactInquiry, InquiryStatus
from app.repositories.contact import ContactInquiryRepository
from app.schemas.contact import ContactCreate, ContactStatusUpdate
from app.services.email_service import EmailService


class ContactService:
    def __init__(self, repo: ContactInquiryRepository, email_service: EmailService, notification_email: str):
        self.repo = repo
        self.email_service = email_service
        self.notification_email = notification_email

    async def submit(self, data: ContactCreate, *, ip_address: str | None, user_agent: str | None) -> ContactInquiry:
        is_spam = bool(data.website.strip())

        inquiry = ContactInquiry(
            name=data.name,
            email=data.email,
            company=data.company,
            subject=data.subject,
            message=data.message,
            status=InquiryStatus.SPAM if is_spam else InquiryStatus.NEW,
            ip_address=ip_address,
            user_agent=user_agent,
            honeypot_triggered=is_spam,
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
            f"New contact form submission\n\n"
            f"From: {inquiry.name} <{inquiry.email}>\n"
            f"Company: {inquiry.company or '-'}\n"
            f"Subject: {inquiry.subject}\n"
            f"IP: {inquiry.ip_address or '-'}\n"
            f"Browser: {inquiry.user_agent or '-'}\n\n"
            f"Message:\n{inquiry.message}\n"
        )
        return self.email_service.send(self.notification_email, f"New inquiry: {inquiry.subject}", body)

    def _confirm_to_visitor(self, inquiry: ContactInquiry) -> bool:
        body = (
            f"Hi {inquiry.name},\n\n"
            f"Thanks for reaching out. I've received your message and will get back to you shortly.\n\n"
            f"Your message:\n{inquiry.message}\n"
        )
        return self.email_service.send(inquiry.email, "We received your message", body)

    async def list_all(self) -> list[ContactInquiry]:
        return await self.repo.list_all()

    async def update_status(self, inquiry_id: uuid.UUID, data: ContactStatusUpdate) -> ContactInquiry:
        inquiry = await self.repo.get_by_id(inquiry_id)
        if inquiry is None:
            raise NotFoundError(f"Inquiry '{inquiry_id}' not found.")
        inquiry.status = data.status
        if data.admin_notes is not None:
            inquiry.admin_notes = data.admin_notes
        await self.repo.update(inquiry)
        return inquiry

'@
Set-Content -Path "backend\app\services\contact_service.py" -Value $content -Encoding utf8
Write-Host "Updated: backend\app\services\contact_service.py"

$content = @'
import { siteConfig } from '@/lib/config';

const links = [
  { label: 'GitHub', href: siteConfig.github },
  { label: 'LinkedIn', href: siteConfig.linkedin },
  { label: 'Upwork', href: siteConfig.upwork },
  { label: 'Email', href: siteConfig.emailHref },
];

export default function Footer() {
  return (
    <footer className="relative z-10 mt-16 pt-8 border-t border-border flex flex-wrap items-center justify-between gap-4">
      <p className="text-xs text-text-3">
        © {new Date().getFullYear()} {siteConfig.name}. Built and deployed end-to-end.
      </p>
      <nav className="flex gap-5" aria-label="Social links">
        {links.map((l) => (
          <a
            key={l.label}
            href={l.href}
            target={l.href.startsWith('http') ? '_blank' : undefined}
            rel={l.href.startsWith('http') ? 'noopener noreferrer' : undefined}
            className="text-xs font-semibold text-text-2 hover:text-brand-blue transition-colors"
          >
            {l.label}
          </a>
        ))}
      </nav>
    </footer>
  );
}

'@
Set-Content -Path "frontend\components\Footer.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\components\Footer.tsx"

$content = @'
/**
 * Central site configuration.
 *
 * Every component imports personal info and links from here — nothing is
 * hardcoded elsewhere. Updating an email address, social link, or project
 * entry means editing this one file, not hunting through every page.
 *
 * PROJECTS array: deliberately starts with only what's verifiably real —
 * this platform itself, pointing at its actual GitHub repo. Add real
 * projects here as they're shipped; each one needs an actual repo/demo
 * link or an honest "Deployment Coming Soon" state — never an empty or
 * broken button.
 */

export const siteConfig = {
  name: 'Abdul Wahab',
  title: 'AI Automation Engineer',
  email: 'wahab23076@gmail.com',
  emailHref: 'mailto:wahab23076@gmail.com',
  github: 'https://github.com/Abdul2517',
  githubUsername: 'Abdul2517',
  linkedin: 'https://www.linkedin.com/in/abdulwahab-ml/',
  upwork: 'https://www.upwork.com/freelancers/abdulw150',
};

export type ProjectStatus = 'production' | 'in_development' | 'open_source';

export const STATUS_LABELS: Record<ProjectStatus, string> = {
  production: 'Production Ready',
  in_development: 'In Development',
  open_source: 'Open Source',
};

export interface Project {
  name: string;
  category: string;
  status: ProjectStatus;
  description: string;
  techStack: string[];
  keyFeatures: string[];
  githubUrl: string | null;
  liveUrl: string | null;
}

export const projects: Project[] = [
  {
    name: 'AI Automation Platform',
    category: 'Full-Stack AI SaaS',
    status: 'production',
    description:
      'A multi-tenant workflow automation platform with a real Celery-based execution engine, role-based access control, and a full audit trail for every AI-driven run — the actual system this site is built on top of.',
    techStack: ['FastAPI', 'PostgreSQL', 'Celery', 'Redis', 'Next.js', 'TypeScript'],
    keyFeatures: [
      'Multi-tenant organizations with role-based access control',
      'Real workflow execution engine with per-node audit logs',
      'Team invites, self-serve registration, and a working contact system',
    ],
    githubUrl: 'https://github.com/Abdul2517/flowmind-ai',
    liveUrl: null,
  },
];

export const testimonials: { quote: string; source: string }[] = [
  // Intentionally empty — no fabricated quotes. Populate only with real,
  // permission-cleared client feedback.
];

'@
Set-Content -Path "frontend\lib\config.ts" -Value $content -Encoding utf8
Write-Host "Updated: frontend\lib\config.ts"

$content = @'
'use client';

import { useEffect, useState } from 'react';
import AppShell from '@/components/AppShell';
import StatusPill from '@/components/StatusPill';
import { api, ApiError } from '@/lib/api';
import { Inquiry, InquiryStatus } from '@/lib/types';
import { useToast } from '@/components/Toast';

export default function InquiriesPage() {
  const { toast } = useToast();
  const [inquiries, setInquiries] = useState<Inquiry[]>([]);
  const [loaded, setLoaded] = useState(false);

  async function load() {
    try {
      setInquiries(await api.get<Inquiry[]>('/contact'));
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to load inquiries', 'error');
    } finally {
      setLoaded(true);
    }
  }

  useEffect(() => { load(); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  async function updateStatus(id: string, status: InquiryStatus) {
    try {
      await api.patch(`/contact/${id}`, { status });
      toast('Inquiry updated');
      load();
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to update inquiry', 'error');
    }
  }

  return (
    <AppShell>
      <div className="flex items-center justify-between mb-6 flex-wrap gap-2">
        <h1 className="text-lg font-bold">Contact Inquiries</h1>
        <span className="text-xs text-text-2">
          Visitors reach you via <code className="font-mono">/contact</code> — no account needed on their end.
        </span>
      </div>

      {!loaded ? (
        <div className="text-sm text-text-2 py-10 text-center">Loading…</div>
      ) : inquiries.length === 0 ? (
        <div className="text-sm text-text-2 py-10 text-center glass-card">No inquiries yet — share your /contact page to start receiving them.</div>
      ) : (
        <div className="glass-card overflow-hidden">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-[11px] uppercase text-text-3 border-b border-border">
                <th className="px-4 py-3 font-semibold">From</th>
                <th className="px-4 py-3 font-semibold">Subject</th>
                <th className="px-4 py-3 font-semibold">Status</th>
                <th className="px-4 py-3 font-semibold">Received</th>
                <th className="px-4 py-3 font-semibold"></th>
              </tr>
            </thead>
            <tbody>
              {inquiries.map((i) => (
                <tr key={i.id} className="border-b border-border last:border-0 align-top">
                  <td className="px-4 py-3 text-text-1 font-medium">
                    {i.name}
                    <div className="text-[11px] text-text-3 font-normal">{i.email}{i.company && ` · ${i.company}`}</div>
                  </td>
                  <td className="px-4 py-3">
                    {i.subject}
                    <div className="text-[11px] text-text-3">{i.message.slice(0, 60)}{i.message.length > 60 && '…'}</div>
                    {(i.ip_address || i.user_agent) && (
                      <div className="text-[10px] text-text-3 mt-1 font-mono">
                        {i.ip_address && `IP: ${i.ip_address}`}
                        {i.ip_address && i.user_agent && ' · '}
                        {i.user_agent && i.user_agent.slice(0, 40)}
                      </div>
                    )}
                  </td>
                  <td className="px-4 py-3"><StatusPill status={i.status} /></td>
                  <td className="px-4 py-3 text-text-2">{new Date(i.created_at).toLocaleDateString()}</td>
                  <td className="px-4 py-3 whitespace-nowrap">
                    {i.status !== 'resolved' && (
                      <button onClick={() => updateStatus(i.id, 'resolved')} className="text-[11.5px] font-bold text-brand-blue mr-3">
                        Mark resolved
                      </button>
                    )}
                    {i.status === 'new' && (
                      <button onClick={() => updateStatus(i.id, 'in_progress')} className="text-[11.5px] font-bold text-brand-blue">
                        In progress
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </AppShell>
  );
}

'@
Set-Content -Path "frontend\app\inquiries\page.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\inquiries\page.tsx"

$content = @'
'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useEffect } from 'react';
import { useAuth } from '@/lib/auth-context';
import { siteConfig } from '@/lib/config';

const NAV_ITEMS = [
  { href: '/dashboard', label: 'Dashboard', icon: '▦' },
  { href: '/templates', label: 'Templates', icon: '▤' },
  { href: '/workflows', label: 'Workflows', icon: '⌘' },
  { href: '/team', label: 'Team', icon: '👥' },
  { href: '/inquiries', label: 'Inquiries', icon: '✉' },
];

export default function AppShell({ children }: { children: React.ReactNode }) {
  const { user, loading, logout } = useAuth();
  const pathname = usePathname();

  useEffect(() => {
    if (!loading && !user && typeof window !== 'undefined') {
      window.location.href = '/login';
    }
  }, [loading, user]);

  if (loading || !user) {
    return (
      <div className="min-h-screen flex items-center justify-center text-text-2 text-sm">
        Loading…
      </div>
    );
  }

  return (
    <div className="grid grid-cols-[220px,1fr] min-h-screen">
      <aside className="bg-[#0B0D14] border-r border-border p-5 flex flex-col">
        <div className="flex items-center gap-2 font-bold text-base mb-7 px-1.5">
          <span className="w-[22px] h-[22px] rounded-md bg-brand-gradient" />
          {siteConfig.title}
        </div>
        <nav className="flex flex-col gap-0.5">
          {NAV_ITEMS.map((item) => (
            <Link
              key={item.href}
              href={item.href}
              className={`flex items-center gap-2.5 px-3 py-2.5 rounded-lg text-sm ${
                pathname === item.href ? 'bg-panel-2 text-text-1' : 'text-text-2 hover:text-text-1'
              }`}
            >
              <span>{item.icon}</span>
              {item.label}
            </Link>
          ))}
        </nav>
        <div className="mt-auto pt-3.5 border-t border-border">
          <div className="text-sm font-semibold">{user.full_name}</div>
          <div className="text-[11px] text-text-3 capitalize">{user.role}</div>
          <button onClick={logout} className="text-xs text-danger mt-2.5">
            Log out
          </button>
        </div>
      </aside>
      <main className="p-8 overflow-y-auto">{children}</main>
    </div>
  );
}

'@
Set-Content -Path "frontend\components\AppShell.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\components\AppShell.tsx"

$content = @'
"""
Contact form schemas.

`website` is a honeypot field — hidden from real visitors via CSS, never
filled by a human. Bots that blindly fill every input field trip it,
giving free, invisible spam detection with zero user-facing friction.

Two response schemas, deliberately: `ContactResponse` (returned to the
anonymous submitter after posting the form) excludes ip_address/user_agent
— there's no reason to echo a visitor's own tracking data back to them.
`ContactAdminResponse` extends it with that metadata for the admin-only
list/update endpoints, where it's actually useful for reviewing inquiries.
"""

import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, EmailStr, Field

from app.models.contact import InquiryStatus


class ContactCreate(BaseModel):
    name: str = Field(min_length=1, max_length=255)
    email: EmailStr
    company: str | None = Field(default=None, max_length=255)
    subject: str = Field(min_length=1, max_length=255)
    message: str = Field(min_length=1, max_length=5000)
    website: str = Field(default="", max_length=200)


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


class ContactAdminResponse(ContactResponse):
    ip_address: str | None
    user_agent: str | None


class ContactStatusUpdate(BaseModel):
    status: InquiryStatus
    admin_notes: str | None = None

'@
Set-Content -Path "backend\app\schemas\contact.py" -Value $content -Encoding utf8
Write-Host "Updated: backend\app\schemas\contact.py"

$content = @'
'use client';

import { useState } from 'react';
import Link from 'next/link';
import { useAuth } from '@/lib/auth-context';
import { ApiError } from '@/lib/api';
import { siteConfig } from '@/lib/config';

export default function LoginPage() {
  const { login } = useAuth();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError('');
    setLoading(true);
    try {
      await login(email, password);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Something went wrong.');
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="min-h-screen flex items-center justify-center p-6">
      <div className="w-full max-w-[380px] glass-card p-9">
        <div className="flex items-center justify-center gap-2 font-bold text-base mb-7">
          <span className="w-[22px] h-[22px] rounded-md bg-brand-gradient" />
          {siteConfig.title}
        </div>
        <h2 className="text-xl font-bold text-center mb-1.5">Welcome back</h2>
        <p className="text-center text-sm text-text-2 mb-6">Log in to your workspace</p>

        {error && <div className="bg-danger/10 border border-danger/30 text-danger text-xs px-3.5 py-2.5 rounded-lg mb-3.5">{error}</div>}

        <form onSubmit={handleSubmit}>
          <div className="mb-3.5">
            <label className="field-label">Email</label>
            <input type="email" required className="field-input" value={email} onChange={(e) => setEmail(e.target.value)} placeholder="you@company.com" />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Password</label>
            <input type="password" required className="field-input" value={password} onChange={(e) => setPassword(e.target.value)} placeholder="••••••••" />
          </div>
          <button type="submit" disabled={loading} className="btn-primary w-full justify-center mt-1.5 disabled:opacity-60">
            {loading ? 'Logging in…' : 'Log in'}
          </button>
        </form>
        <p className="text-center text-sm text-text-2 mt-4.5">
          Don&apos;t have an account?{' '}
          <Link href="/register" className="text-brand-blue font-semibold">
            Sign up
          </Link>
        </p>
      </div>
    </div>
  );
}

'@
Set-Content -Path "frontend\app\login\page.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\login\page.tsx"

$content = @'
// Mirrors backend/app/schemas/*.py response shapes. Kept as plain types (not
// generated) since the API surface is small enough that hand-matching is
// faster than wiring an OpenAPI codegen step for this project's size.

export type UserRole = 'admin' | 'manager' | 'employee' | 'viewer';

export interface User {
  id: string;
  email: string;
  full_name: string;
  role: UserRole;
  organization_id: string;
  is_active: boolean;
  is_verified: boolean;
  created_at: string;
}

export interface TokenResponse {
  access_token: string;
  refresh_token: string;
  token_type: string;
}

export interface Template {
  id: string;
  slug: string;
  name: string;
  description: string;
  category: string;
  icon: string;
  default_nodes: Array<Record<string, unknown>>;
  created_at: string;
}

export type WorkflowStatus = 'draft' | 'active' | 'paused' | 'archived';

export interface WorkflowListItem {
  id: string;
  name: string;
  status: WorkflowStatus;
  template_id: string | null;
  created_at: string;
  updated_at: string;
}

export interface WorkflowNode {
  id: string;
  node_type: string;
  label: string;
  order_index: number;
  position_x: number;
  position_y: number;
  config: Record<string, unknown>;
}

export interface Workflow extends WorkflowListItem {
  organization_id: string;
  description: string | null;
  nodes: WorkflowNode[];
}

export type ExecutionStatus = 'pending' | 'running' | 'success' | 'failed' | 'cancelled';

export interface Execution {
  id: string;
  workflow_id: string;
  status: ExecutionStatus;
  triggered_by: string;
  started_at: string | null;
  completed_at: string | null;
  duration_ms: number | null;
  error_message: string | null;
  created_at: string;
}

export interface Member {
  id: string;
  email: string;
  full_name: string;
  role: UserRole;
  is_active: boolean;
  is_verified: boolean;
  created_at: string;
}

export type InquiryStatus = 'new' | 'in_progress' | 'resolved' | 'spam';

export interface Inquiry {
  id: string;
  name: string;
  email: string;
  company: string | null;
  subject: string;
  message: string;
  status: InquiryStatus;
  admin_notes: string | null;
  ip_address: string | null;
  user_agent: string | null;
  created_at: string;
}

'@
Set-Content -Path "frontend\lib\types.ts" -Value $content -Encoding utf8
Write-Host "Updated: frontend\lib\types.ts"

$content = @'
import Link from 'next/link';
import Footer from '@/components/Footer';
import GithubStatsBadge from '@/components/GithubStats';
import { siteConfig, projects, testimonials, STATUS_LABELS } from '@/lib/config';

const inputs = [
  { icon: '🎯', label: 'Lead Captured' },
  { icon: '💬', label: 'Customer Message' },
  { icon: '📄', label: 'Document Uploaded' },
  { icon: '📅', label: 'Meeting Scheduled' },
];
const outputs = [
  { icon: '📇', label: 'CRM Updated Automatically' },
  { icon: '📝', label: 'Proposal Generated' },
  { icon: '🧾', label: 'Invoice Created' },
  { icon: '📊', label: 'Dashboard Updated' },
];
const benefits = [
  { icon: '⏱', title: 'Save 20+ Hours Weekly', body: 'Automate the repetitive work eating into your team\u2019s week.' },
  { icon: '💲', title: 'Reduce Operating Costs', body: 'Cut manual overhead without cutting headcount.' },
  { icon: '🔁', title: 'Automate Repetitive Tasks', body: 'From lead intake to invoicing, handled end-to-end.' },
  { icon: '📈', title: 'Scale Without Hiring', body: 'Handle 10x the volume with the same team size.' },
  { icon: '⚡', title: 'Instant AI Decisions', body: 'Classification, scoring, and routing in real time.' },
];
const process = [
  { num: '01', icon: '🔍', title: 'DISCOVERY', body: 'Understand your workflow, tools, and bottlenecks.' },
  { num: '02', icon: '🧩', title: 'DESIGN', body: 'Plan the AI architecture around your actual process.' },
  { num: '03', icon: '💻', title: 'BUILD', body: 'Develop a production-ready solution, not a prototype.' },
  { num: '04', icon: '☁️', title: 'DEPLOY', body: 'Cloud deployment with your existing integrations.' },
  { num: '05', icon: '📊', title: 'OPTIMIZE', body: 'Monitoring, analytics, and continuous improvement.' },
];

const services = [
  { icon: '🤖', title: 'AI Agents', body: 'Autonomous agents that plan, decide, and act on real business tasks.' },
  { icon: '💬', title: 'RAG Chatbots', body: 'Chatbots grounded in your own documents, with source citations.' },
  { icon: '⚙️', title: 'Business Automation', body: 'End-to-end workflows connecting your tools into one system.' },
  { icon: '🔌', title: 'FastAPI APIs', body: 'Clean, typed, documented backends built to scale.' },
  { icon: '🧠', title: 'LLM Integrations', body: 'OpenAI, Claude, and Gemini wired into your actual product.' },
  { icon: '📄', title: 'Document Processing', body: 'OCR, extraction, and structured data from messy files.' },
  { icon: '🔗', title: 'Data Pipelines', body: 'Reliable ETL between your APIs, databases, and vector stores.' },
  { icon: '🐍', title: 'Python Automation', body: 'Scripts and services that quietly do the boring work forever.' },
];

const techStack = [
  'Python', 'FastAPI', 'OpenAI', 'Claude', 'Gemini', 'LangChain', 'LangGraph', 'CrewAI',
  'PostgreSQL', 'Docker', 'AWS', 'Playwright', 'Selenium', 'React', 'Next.js', 'Celery',
];

const whyMe = [
  { icon: '✅', title: 'Production-Ready Code', body: 'Not prototypes \u2014 clean architecture, tested, ready to ship.' },
  { icon: '📐', title: 'Scalable Architecture', body: 'Built to handle real load from day one, not bolted on later.' },
  { icon: '💼', title: 'Business-First Thinking', body: 'Every system is judged by the outcome it produces, not its cleverness.' },
  { icon: '🗣', title: 'Clear Communication', body: 'You always know exactly what\u2019s built and what\u2019s next.' },
  { icon: '📚', title: 'Full Documentation', body: 'Handoff-ready docs, not tribal knowledge stuck in my head.' },
  { icon: '🤝', title: 'Long-Term Support', body: 'I stay reachable after delivery \u2014 this isn\u2019t a drive-by build.' },
];

const STATUS_COLORS: Record<string, string> = {
  production: 'text-success bg-success/12',
  in_development: 'text-warning bg-warning/12',
  open_source: 'text-brand-blue bg-brand-blue/12',
};

export default function HomePage() {
  return (
    <div className="min-h-screen p-6 md:p-10">
      <div className="max-w-[1260px] mx-auto">
        <div
          className="relative overflow-hidden rounded-[26px] border border-border p-8 md:p-14 shadow-[0_40px_100px_-30px_rgba(0,0,0,0.6)]"
          style={{
            background:
              'radial-gradient(ellipse 900px 500px at 15% 0%, rgba(94,143,255,0.13), transparent 60%), radial-gradient(ellipse 700px 500px at 100% 30%, rgba(155,109,255,0.10), transparent 60%), linear-gradient(180deg, #0C0E16 0%, #08090E 100%)',
          }}
        >
          <nav className="relative z-10 flex items-center justify-between mb-4 flex-wrap gap-4">
            <div className="flex items-center gap-2 font-bold text-base">
              <span className="w-6 h-6 rounded-md bg-brand-gradient" />
              {siteConfig.name}
            </div>
            <div className="flex flex-wrap items-center gap-x-6 gap-y-2 text-sm font-medium text-text-2">
              <a href="#services" className="hover:text-text-1">Services</a>
              <a href="#projects" className="hover:text-text-1">Projects</a>
              <a href="#stack" className="hover:text-text-1">Tech Stack</a>
              <a href={siteConfig.github} target="_blank" rel="noopener noreferrer" className="hover:text-text-1">GitHub</a>
              <a href={siteConfig.linkedin} target="_blank" rel="noopener noreferrer" className="hover:text-text-1">LinkedIn</a>
              <Link href="/login" className="hover:text-text-1">Live Demo</Link>
            </div>
            <div className="flex items-center gap-3">
              <Link href="/contact" className="text-sm font-semibold text-text-2 hover:text-text-1 px-1">
                Send Message
              </Link>
              <a href={siteConfig.upwork} target="_blank" rel="noopener noreferrer" className="btn-primary">
                Hire on Upwork →
              </a>
            </div>
          </nav>
          <div className="relative z-10 mb-10"><GithubStatsBadge /></div>

          <div className="relative z-10 grid md:grid-cols-[1fr,1.15fr] gap-12 items-center">
            <div>
              <span className="inline-flex items-center gap-2 text-[11.5px] font-bold tracking-widest text-white bg-brand-gradient px-4 py-2 rounded-full mb-7 shadow-[0_8px_24px_-6px_rgba(94,143,255,0.5)]">
                <span className="w-1.5 h-1.5 rounded-full bg-white animate-pulse" />
                AVAILABLE FOR NEW PROJECTS
              </span>
              <h1 className="text-[36px] md:text-[52px] font-black leading-[1.05] tracking-tight">
                Build AI Agents That
                <br />
                <span className="bg-brand-gradient bg-clip-text text-transparent">Actually Save Businesses Time</span>
              </h1>
              <p className="text-sm text-text-2 leading-relaxed max-w-[420px] mt-6">
                I help startups and businesses build AI agents, automate workflows, create RAG chatbots, integrate OpenAI &amp; Claude, and develop production-ready FastAPI backends.
              </p>
              <div className="flex gap-3 mt-7 flex-wrap">
                <a href={siteConfig.upwork} target="_blank" rel="noopener noreferrer" className="btn-primary">
                  Hire on Upwork →
                </a>
                <a href="#projects" className="btn-ghost">
                  View Portfolio
                </a>
              </div>
            </div>

            <div className="relative grid grid-cols-[1fr,180px,1fr] items-center gap-0 min-h-[340px]">
              <div className="flex flex-col gap-3.5 relative z-10">
                {inputs.map((item) => (
                  <div
                    key={item.label}
                    className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold transition-all hover:border-border-strong hover:-translate-y-0.5"
                  >
                    <span className="w-9 h-9 rounded-lg bg-brand-blue/15 text-brand-blue flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>

              <div className="relative flex items-center justify-center">
                <div className="absolute w-[220px] h-[220px] rounded-full bg-brand-blue/30 blur-2xl" />
                <div className="relative w-[168px] h-[168px] rounded-full flex flex-col items-center justify-center gap-2 bg-gradient-to-b from-[#12151F] to-[#0A0C13] shadow-[0_20px_50px_-12px_rgba(94,143,255,0.4)]">
                  <span className="text-4xl">🤖</span>
                  <span className="text-[11px] font-extrabold tracking-wide text-center uppercase leading-tight">
                    AI Automation
                    <br />
                    Engine
                  </span>
                </div>
              </div>

              <div className="flex flex-col gap-3.5 relative z-10">
                {outputs.map((item) => (
                  <div
                    key={item.label}
                    className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold transition-all hover:border-border-strong hover:-translate-y-0.5"
                  >
                    <span className="w-9 h-9 rounded-lg bg-success/15 text-success flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>
            </div>
          </div>

          <div className="relative z-10 mt-10 bg-panel border border-border rounded-2xl p-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">WHAT YOU ACTUALLY GET</p>
            <div className="grid grid-cols-2 md:grid-cols-5 gap-5">
              {benefits.map((b) => (
                <div key={b.title} className="flex items-start gap-3">
                  <div className="w-11 h-11 rounded-full bg-gradient-to-br from-brand-blue/15 to-brand-purple/10 border border-border-strong flex items-center justify-center text-lg text-brand-purple flex-shrink-0">
                    {b.icon}
                  </div>
                  <div>
                    <h4 className="text-sm font-extrabold mb-1">{b.title}</h4>
                    <p className="text-[11.5px] text-text-2 leading-relaxed">{b.body}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>

          <div className="relative z-10 mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">HOW WE&apos;LL WORK TOGETHER</p>
            <div className="grid grid-cols-2 md:grid-cols-5 gap-4">
              {process.map((p) => (
                <div key={p.num} className="bg-panel border border-border rounded-2xl p-5 transition-all hover:border-border-strong hover:-translate-y-1">
                  <span className="inline-flex items-center justify-center w-6 h-6 rounded-full bg-brand-gradient text-white text-[10.5px] font-extrabold mb-3.5 shadow-[0_6px_16px_-4px_rgba(94,143,255,0.5)]">
                    {p.num}
                  </span>
                  <div className="text-xl mb-3">{p.icon}</div>
                  <h4 className="text-sm font-extrabold tracking-wide mb-1.5">{p.title}</h4>
                  <p className="text-[11.5px] text-text-2 leading-relaxed">{p.body}</p>
                </div>
              ))}
            </div>
          </div>

          <div id="services" className="relative z-10 mt-16 scroll-mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">WHAT I BUILD</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Featured Services</h2>
            <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
              {services.map((s) => (
                <div key={s.title} className="bg-panel border border-border rounded-2xl p-5 transition-all hover:border-border-strong hover:-translate-y-1 hover:shadow-[0_20px_40px_-20px_rgba(94,143,255,0.4)]">
                  <div className="text-2xl mb-3">{s.icon}</div>
                  <h4 className="text-sm font-extrabold mb-1.5">{s.title}</h4>
                  <p className="text-[11.5px] text-text-2 leading-relaxed">{s.body}</p>
                </div>
              ))}
            </div>
          </div>

          <div id="projects" className="relative z-10 mt-16 scroll-mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">PROOF OF WORK</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Featured Projects</h2>
            <div className="grid md:grid-cols-2 gap-5">
              {projects.map((p) => (
                <div key={p.name} className="bg-panel border border-border rounded-2xl overflow-hidden transition-all hover:border-border-strong">
                  <div className="h-36 bg-gradient-to-br from-brand-blue/15 to-brand-purple/10 flex items-center justify-center text-text-3 text-xs font-bold tracking-widest uppercase">
                    {p.category}
                  </div>
                  <div className="p-6">
                    <div className="flex items-center justify-between gap-2 mb-3">
                      <h4 className="text-base font-extrabold">{p.name}</h4>
                      <span className={`status-pill ${STATUS_COLORS[p.status]}`}>{STATUS_LABELS[p.status]}</span>
                    </div>
                    <div className="flex flex-wrap gap-1.5 mb-4">
                      {p.techStack.map((tag) => (
                        <span key={tag} className="text-[10px] font-bold text-brand-blue bg-brand-blue/12 px-2 py-1 rounded-md">{tag}</span>
                      ))}
                    </div>
                    <p className="text-[11.5px] text-text-2 leading-relaxed mb-3">{p.description}</p>
                    <ul className="mb-4 space-y-1">
                      {p.keyFeatures.map((f) => (
                        <li key={f} className="text-[11px] text-text-2 flex gap-2"><span className="text-success">✓</span>{f}</li>
                      ))}
                    </ul>
                    <div className="flex gap-2">
                      {p.liveUrl ? (
                        <a href={p.liveUrl} target="_blank" rel="noopener noreferrer" className="text-[11.5px] font-bold text-text-1 bg-panel-2 border border-border px-3 py-1.5 rounded-md">Live Demo</a>
                      ) : (
                        <span className="text-[11.5px] font-bold text-text-3 bg-panel-2 border border-border px-3 py-1.5 rounded-md cursor-default">Deployment Coming Soon</span>
                      )}
                      {p.githubUrl && (
                        <a href={p.githubUrl} target="_blank" rel="noopener noreferrer" className="text-[11.5px] font-bold text-brand-blue px-1 py-1.5">View Source Code →</a>
                      )}
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </div>

          <div id="stack" className="relative z-10 mt-16 scroll-mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">TOOLS OF THE TRADE</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Tech Stack</h2>
            <div className="flex flex-wrap justify-center gap-3">
              {techStack.map((t) => (
                <span
                  key={t}
                  className="text-xs font-bold text-text-1 bg-panel border border-border px-4 py-2.5 rounded-full transition-all hover:border-brand-blue hover:text-brand-blue hover:-translate-y-0.5 cursor-default"
                >
                  {t}
                </span>
              ))}
            </div>
          </div>

          <div className="relative z-10 mt-16">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">THE DIFFERENCE</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Why Work With Me</h2>
            <div className="grid grid-cols-2 md:grid-cols-3 gap-5">
              {whyMe.map((w) => (
                <div key={w.title} className="flex items-start gap-3">
                  <div className="w-10 h-10 rounded-full bg-gradient-to-br from-brand-blue/15 to-brand-purple/10 border border-border-strong flex items-center justify-center text-base flex-shrink-0">
                    {w.icon}
                  </div>
                  <div>
                    <h4 className="text-sm font-extrabold mb-1">{w.title}</h4>
                    <p className="text-[11.5px] text-text-2 leading-relaxed">{w.body}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>

          {testimonials.length > 0 && (
            <div className="relative z-10 mt-16">
              <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">CLIENT FEEDBACK</p>
              <h2 className="text-center text-2xl font-extrabold mb-8">Testimonials</h2>
              <div className="grid md:grid-cols-3 gap-5">
                {testimonials.map((t, i) => (
                  <div key={i} className="bg-panel border border-border rounded-2xl p-6">
                    <p className="text-[13px] text-text-1 leading-relaxed mb-4">&ldquo;{t.quote}&rdquo;</p>
                    <div className="text-xs font-bold">{t.source}</div>
                  </div>
                ))}
              </div>
            </div>
          )}

          <div className="relative z-10 mt-16 bg-gradient-to-br from-brand-blue/12 to-brand-purple/8 border border-border-strong rounded-2xl p-10 text-center">
            <h3 className="text-2xl font-extrabold mb-3">Let&apos;s Build Your AI Automation</h3>
            <p className="text-sm text-text-2 max-w-[440px] mx-auto mb-7">
              Tell me what&apos;s eating your team&apos;s time — I&apos;ll tell you honestly whether AI can fix it, and what that would actually take.
            </p>
            <div className="flex gap-3 justify-center flex-wrap">
              <Link href="/contact" className="btn-primary">Send Message</Link>
              <a href={siteConfig.upwork} target="_blank" rel="noopener noreferrer" className="btn-ghost">Hire on Upwork</a>
              <a href={siteConfig.emailHref} className="btn-ghost">Email Me</a>
            </div>
          </div>

          <Footer />
        </div>
      </div>
    </div>
  );
}

'@
Set-Content -Path "frontend\app\page.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\page.tsx"

$content = @'
'use client';

import { useState, useId } from 'react';
import Link from 'next/link';
import { api, ApiError } from '@/lib/api';
import { siteConfig } from '@/lib/config';

export default function ContactPage() {
  const [form, setForm] = useState({ name: '', email: '', company: '', subject: '', message: '', website: '' });
  const [status, setStatus] = useState<{ type: 'success' | 'error'; text: string } | null>(null);
  const [loading, setLoading] = useState(false);
  const statusId = useId();

  function update(key: keyof typeof form) {
    return (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => setForm((f) => ({ ...f, [key]: e.target.value }));
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setLoading(true);
    setStatus(null);
    try {
      await api.post('/contact', form);
      setStatus({ type: 'success', text: "Thanks — I've received your message and will get back to you shortly." });
      setForm({ name: '', email: '', company: '', subject: '', message: '', website: '' });
    } catch (err) {
      setStatus({ type: 'error', text: err instanceof ApiError ? err.message : 'Something went wrong — please try again or email me directly.' });
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="min-h-screen flex items-center justify-center p-6">
      <div className="w-full max-w-[480px] glass-card p-9">
        <Link href="/" className="flex items-center justify-center gap-2 font-bold text-base mb-6">
          <span className="w-[22px] h-[22px] rounded-md bg-brand-gradient" />
          {siteConfig.name}
        </Link>
        <h2 className="text-xl font-bold text-center mb-1.5">Get in touch</h2>
        <p className="text-center text-sm text-text-2 mb-6">Tell me about your workflow and I&apos;ll get back to you.</p>

        {status && (
          <div
            id={statusId}
            role="status"
            aria-live="polite"
            className={`text-xs px-3.5 py-2.5 rounded-lg mb-4 ${status.type === 'success' ? 'bg-success/10 border border-success/30 text-success' : 'bg-danger/10 border border-danger/30 text-danger'}`}
          >
            {status.text}
          </div>
        )}

        <form onSubmit={handleSubmit} aria-describedby={status ? statusId : undefined}>
          <div className="mb-3.5">
            <label className="field-label" htmlFor="c-name">Your name</label>
            <input id="c-name" required className="field-input" value={form.name} onChange={update('name')} autoComplete="name" />
          </div>
          <div className="mb-3.5">
            <label className="field-label" htmlFor="c-email">Email</label>
            <input id="c-email" type="email" required className="field-input" value={form.email} onChange={update('email')} autoComplete="email" />
          </div>
          <div className="mb-3.5">
            <label className="field-label" htmlFor="c-company">Company (optional)</label>
            <input id="c-company" className="field-input" value={form.company} onChange={update('company')} autoComplete="organization" />
          </div>
          <div className="mb-3.5">
            <label className="field-label" htmlFor="c-subject">Subject</label>
            <input id="c-subject" required className="field-input" value={form.subject} onChange={update('subject')} />
          </div>
          <div className="mb-3.5">
            <label className="field-label" htmlFor="c-message">Message</label>
            <textarea id="c-message" required rows={4} className="field-input resize-y" value={form.message} onChange={update('message')} />
          </div>
          <div className="absolute -left-[9999px] opacity-0" aria-hidden="true">
            <label htmlFor="c-website">Website</label>
            <input id="c-website" tabIndex={-1} autoComplete="off" value={form.website} onChange={update('website')} />
          </div>
          <button type="submit" disabled={loading} className="btn-primary w-full justify-center mt-1.5 disabled:opacity-60">
            {loading ? 'Sending…' : 'Send message'}
          </button>
        </form>

        <p className="text-center text-xs text-text-3 mt-5">
          Prefer email? <a href={siteConfig.emailHref} className="text-brand-blue font-semibold">{siteConfig.email}</a>
        </p>
      </div>
    </div>
  );
}

'@
Set-Content -Path "frontend\app\contact\page.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\contact\page.tsx"

$content = @'
'use client';

import { useEffect, useState } from 'react';
import { siteConfig } from '@/lib/config';

interface GithubStats {
  public_repos: number;
  followers: number;
}

export default function GithubStatsBadge() {
  const [stats, setStats] = useState<GithubStats | null>(null);

  useEffect(() => {
    fetch(`https://api.github.com/users/${siteConfig.githubUsername}`)
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => data && setStats({ public_repos: data.public_repos, followers: data.followers }))
      .catch(() => setStats(null));
  }, []);

  if (!stats) return null;

  return (
    <div className="flex gap-4 text-[11px] text-text-2 font-semibold">
      <span>{stats.public_repos} public repos</span>
      <span aria-hidden="true">·</span>
      <span>{stats.followers} followers</span>
    </div>
  );
}

'@
Set-Content -Path "frontend\components\GithubStats.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\components\GithubStats.tsx"

$content = @'
'use client';

import { useState } from 'react';
import Link from 'next/link';
import { useAuth } from '@/lib/auth-context';
import { ApiError } from '@/lib/api';
import { siteConfig } from '@/lib/config';

export default function RegisterPage() {
  const { register } = useAuth();
  const [form, setForm] = useState({ full_name: '', organization_name: '', email: '', password: '' });
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  function update(key: keyof typeof form) {
    return (e: React.ChangeEvent<HTMLInputElement>) => setForm((f) => ({ ...f, [key]: e.target.value }));
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError('');
    setLoading(true);
    try {
      await register(form);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Something went wrong.');
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="min-h-screen flex items-center justify-center p-6">
      <div className="w-full max-w-[380px] glass-card p-9">
        <div className="flex items-center justify-center gap-2 font-bold text-base mb-7">
          <span className="w-[22px] h-[22px] rounded-md bg-brand-gradient" />
          {siteConfig.title}
        </div>
        <h2 className="text-xl font-bold text-center mb-1.5">Create your workspace</h2>
        <p className="text-center text-sm text-text-2 mb-6">Start automating in under 2 minutes</p>

        {error && <div className="bg-danger/10 border border-danger/30 text-danger text-xs px-3.5 py-2.5 rounded-lg mb-3.5">{error}</div>}

        <form onSubmit={handleSubmit}>
          <div className="mb-3.5">
            <label className="field-label">Full name</label>
            <input required className="field-input" value={form.full_name} onChange={update('full_name')} placeholder="Jane Doe" />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Organization name</label>
            <input required className="field-input" value={form.organization_name} onChange={update('organization_name')} placeholder="Acme Corp" />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Email</label>
            <input type="email" required className="field-input" value={form.email} onChange={update('email')} placeholder="you@company.com" />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Password</label>
            <input type="password" required minLength={8} className="field-input" value={form.password} onChange={update('password')} placeholder="At least 8 characters" />
          </div>
          <button type="submit" disabled={loading} className="btn-primary w-full justify-center mt-1.5 disabled:opacity-60">
            {loading ? 'Creating account…' : 'Create account'}
          </button>
        </form>
        <p className="text-center text-sm text-text-2 mt-4.5">
          Already have an account?{' '}
          <Link href="/login" className="text-brand-blue font-semibold">
            Log in
          </Link>
        </p>
      </div>
    </div>
  );
}

'@
Set-Content -Path "frontend\app\register\page.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\register\page.tsx"

