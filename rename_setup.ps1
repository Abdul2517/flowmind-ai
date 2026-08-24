# Rename FlowMind AI -> AI Automation (backend)

$content = @'
"""
Application configuration.

Design decision: we use pydantic-settings instead of raw os.environ calls or a
plain .env parser. This gives us three things a hand-rolled config module does not:
    1. Type coercion + validation at process startup (fail fast, not at 2am in prod).
    2. A single source of truth that is import-able and mockable in tests.
    3. Free documentation — every setting is declared once with its type and default.

Common mistake this avoids: scattering os.getenv("SOME_KEY") calls across the
codebase. That pattern means a missing env var blows up deep inside a request
handler instead of at startup, and there is no single place to see what
configuration the app actually needs.
"""

from functools import lru_cache
from typing import List, Literal

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore",
    )

    # --- Application ---
    PROJECT_NAME: str = "AI Automation"
    API_V1_PREFIX: str = "/api/v1"
    ENVIRONMENT: Literal["development", "staging", "production"] = "development"
    DEBUG: bool = False

    # --- Security ---
    SECRET_KEY: str = Field(..., min_length=32)
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 30
    REFRESH_TOKEN_EXPIRE_DAYS: int = 7

    # --- CORS ---
    # Stored as a raw string, not List[AnyHttpUrl]. Reason: pydantic-settings treats any
    # list/complex-typed field as JSON and tries to json.loads() the raw env value BEFORE
    # any field_validator runs — so a plain comma-separated string like
    # "http://localhost:3000,http://localhost:5173" crashes at the settings-source level,
    # never even reaching a validator that could reformat it. Keeping this as a plain str
    # and exposing a computed property sidesteps that entirely and is the pattern
    # pydantic-settings' own docs recommend for comma-separated env lists.
    BACKEND_CORS_ORIGINS: str = ""

    @property
    def cors_origins_list(self) -> List[str]:
        if not self.BACKEND_CORS_ORIGINS:
            return []
        return [origin.strip() for origin in self.BACKEND_CORS_ORIGINS.split(",") if origin.strip()]

    # --- Database ---
    POSTGRES_SERVER: str = "localhost"
    POSTGRES_PORT: int = 5432
    POSTGRES_USER: str = "flowmind"
    POSTGRES_PASSWORD: str = Field(..., min_length=8)
    POSTGRES_DB: str = "flowmind_ai"
    DATABASE_POOL_SIZE: int = 10
    DATABASE_MAX_OVERFLOW: int = 20

    @property
    def DATABASE_URI(self) -> str:
        return (
            f"postgresql+asyncpg://{self.POSTGRES_USER}:{self.POSTGRES_PASSWORD}"
            f"@{self.POSTGRES_SERVER}:{self.POSTGRES_PORT}/{self.POSTGRES_DB}"
        )

    # --- Redis / Celery ---
    REDIS_HOST: str = "localhost"
    REDIS_PORT: int = 6379
    REDIS_DB: int = 0

    @property
    def REDIS_URI(self) -> str:
        return f"redis://{self.REDIS_HOST}:{self.REDIS_PORT}/{self.REDIS_DB}"

    CELERY_BROKER_URL: str | None = None
    CELERY_RESULT_BACKEND: str | None = None

    @field_validator("CELERY_BROKER_URL", "CELERY_RESULT_BACKEND", mode="before")
    @classmethod
    def default_celery_urls(cls, v: str | None, info) -> str:
        return v or None  # resolved lazily in workers/celery_app.py using REDIS_URI

    # --- AI Providers (keys are per-organization at runtime; these are platform defaults) ---
    OPENAI_API_KEY: str | None = None
    ANTHROPIC_API_KEY: str | None = None
    GOOGLE_AI_API_KEY: str | None = None

    # --- Rate limiting ---
    RATE_LIMIT_PER_MINUTE: int = 60

    # --- File storage ---
    UPLOAD_MAX_SIZE_MB: int = 25
    UPLOAD_DIR: str = "/data/uploads"

    # --- Email (Contact System) ---
    SMTP_HOST: str = ""
    SMTP_PORT: int = 587
    SMTP_USERNAME: str = ""
    SMTP_PASSWORD: str = ""
    SMTP_FROM_EMAIL: str = "noreply@flowmind.ai"
    SMTP_USE_TLS: bool = True
    CONTACT_NOTIFICATION_EMAIL: str = ""


@lru_cache
def get_settings() -> Settings:
    """
    Cached settings accessor.

    lru_cache means Settings() is constructed exactly once per process and reused
    on every subsequent call/import, instead of re-parsing the environment on every
    request. This is also what makes it trivial to override in tests via
    app.dependency_overrides[get_settings].
    """
    return Settings()

'@
Set-Content -Path "backend\app\core\config.py" -Value $content -Encoding utf8
Write-Host "Updated: backend\app\core\config.py"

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
            f"— The AI Automation team"
        )
        return self.email_service.send(inquiry.email, "We received your message — AI Automation", body)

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
Write-Host "Updated: backend\app\services\contact_service.py"

$content = @'
'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useEffect } from 'react';
import { useAuth } from '@/lib/auth-context';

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

  // Client-side route guard: redirect unauthenticated visitors to /login.
  // This is intentionally simple (no middleware/server-side session check) —
  // honest about what it is: a UX convenience, not a security boundary. The
  // real security boundary is the backend's JWT validation on every API call;
  // a determined visitor bypassing this redirect still can't call any
  // protected endpoint without a valid token, which they can't get without
  // logging in for real.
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
          AI Automation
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
import Link from 'next/link';

const inputs = [
  { icon: '📋', label: 'Form / Request Submitted' },
  { icon: '✉', label: 'Email Received' },
  { icon: '🗄', label: 'Data Entry / Upload' },
  { icon: '💬', label: 'Customer Message' },
];
const outputs = [
  { icon: '✓', label: 'Task Assigned Automatically' },
  { icon: '🔔', label: 'Instant Notifications' },
  { icon: '📊', label: 'Data Updated & Reports Generated' },
  { icon: '✓', label: 'Process Completed Successfully' },
];
const benefits = [
  { icon: '⏱', title: 'Save Time', body: 'Automate repetitive tasks and save valuable time.' },
  { icon: '💲', title: 'Reduce Costs', body: 'Minimize manual work and operational expenses.' },
  { icon: '📈', title: 'Increase Productivity', body: 'Empower your team to focus on high-impact work.' },
  { icon: '🛡', title: 'Improve Accuracy', body: 'Reduce human errors and ensure consistent outcomes.' },
  { icon: '⚡', title: 'Scale Effortlessly', body: 'Build scalable workflows that grow with your business.' },
];
const process = [
  { num: '01', icon: '🔍', title: 'DISCOVER', body: 'We analyze your processes and identify automation opportunities.' },
  { num: '02', icon: '⚙', title: 'DESIGN', body: 'We design custom workflows tailored to your business needs.' },
  { num: '03', icon: '💻', title: 'BUILD', body: 'We build and integrate automations with your tools and systems.' },
  { num: '04', icon: '▶', title: 'DEPLOY', body: 'We test thoroughly and deploy the workflow seamlessly.' },
  { num: '05', icon: '📊', title: 'OPTIMIZE', body: 'We monitor, analyze, and continuously improve for better results.' },
];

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
          {/* NAV */}
          <nav className="relative z-10 flex items-center justify-between mb-14">
            <div className="flex items-center gap-2 font-bold text-base">
              <span className="w-6 h-6 rounded-md bg-brand-gradient" />
              AI Automation
            </div>
            <div className="flex items-center gap-3">
              <Link href="/login" className="text-sm font-semibold text-text-2 hover:text-text-1 px-3">
                Log in
              </Link>
              <Link href="/register" className="btn-primary">
                Start building →
              </Link>
            </div>
          </nav>

          {/* HERO */}
          <div className="relative z-10 grid md:grid-cols-[1fr,1.15fr] gap-12 items-center">
            <div>
              <span className="inline-flex items-center gap-2 text-[11.5px] font-bold tracking-widest text-white bg-brand-gradient px-4 py-2 rounded-full mb-7 shadow-[0_8px_24px_-6px_rgba(94,143,255,0.5)]">
                <span className="w-1.5 h-1.5 rounded-full bg-white animate-pulse" />
                OUR SERVICE
              </span>
              <h1 className="text-[40px] md:text-[58px] font-black uppercase leading-[1.0] tracking-tight">
                Workflow
                <br />
                <span className="bg-brand-gradient bg-clip-text text-transparent">Automation</span>
              </h1>
              <p className="text-lg font-bold mt-6 mb-3">Automate. Optimize. Accelerate.</p>
              <p className="text-sm text-text-2 leading-relaxed max-w-[400px]">
                AI Automation designs intelligent automation workflows that streamline operations, reduce manual work, and drive business efficiency — powered by AI at every step.
              </p>
              <div className="flex gap-3 mt-7">
                <Link href="/register" className="btn-primary">
                  Start Automating →
                </Link>
                <Link href="/contact" className="btn-ghost">
                  Talk to us
                </Link>
              </div>
            </div>

            {/* HUB DIAGRAM */}
            <div className="relative grid grid-cols-[1fr,180px,1fr] items-center gap-0 min-h-[340px]">
              <div className="flex flex-col gap-3.5 relative z-10">
                {inputs.map((item) => (
                  <div key={item.label} className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold">
                    <span className="w-9 h-9 rounded-lg bg-brand-blue/15 text-brand-blue flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>

              <div className="relative flex items-center justify-center">
                <div className="absolute w-[220px] h-[220px] rounded-full bg-brand-blue/30 blur-2xl" />
                <div className="relative w-[168px] h-[168px] rounded-full flex flex-col items-center justify-center gap-2 bg-gradient-to-b from-[#12151F] to-[#0A0C13] shadow-[0_20px_50px_-12px_rgba(94,143,255,0.4)]">
                  <span className="text-4xl">⚙️</span>
                  <span className="text-[11px] font-extrabold tracking-wide text-center uppercase leading-tight">
                    Workflow
                    <br />
                    Automation
                  </span>
                </div>
              </div>

              <div className="flex flex-col gap-3.5 relative z-10">
                {outputs.map((item) => (
                  <div key={item.label} className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold">
                    <span className="w-9 h-9 rounded-lg bg-success/15 text-success flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>
            </div>
          </div>

          {/* BENEFITS */}
          <div className="relative z-10 mt-10 bg-panel border border-border rounded-2xl p-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">BENEFITS FOR YOUR BUSINESS</p>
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

          {/* PROCESS */}
          <div className="relative z-10 mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">OUR WORKFLOW AUTOMATION PROCESS</p>
            <div className="grid grid-cols-2 md:grid-cols-5 gap-4">
              {process.map((p) => (
                <div key={p.num} className="bg-panel border border-border rounded-2xl p-5">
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

          {/* CTA FOOTER */}
          <div className="relative z-10 mt-8 bg-gradient-to-br from-brand-blue/10 to-brand-purple/6 border border-border-strong rounded-2xl p-7 flex flex-wrap items-center justify-between gap-6">
            <div className="flex items-center gap-4">
              <div className="w-13 h-13 w-[52px] h-[52px] rounded-2xl bg-brand-gradient flex items-center justify-center text-2xl flex-shrink-0 shadow-[0_12px_30px_-8px_rgba(94,143,255,0.55)]">
                🚀
              </div>
              <div>
                <h3 className="text-base font-extrabold tracking-wide">AUTOMATE TODAY. GROW TOMORROW.</h3>
                <p className="text-xs text-text-2 mt-1 max-w-[380px]">Let AI Automation help you build intelligent workflows that drive efficiency and unlock your business potential.</p>
              </div>
            </div>
            <div className="flex gap-7 flex-wrap">
              {['🎯 Custom Solutions', '🔒 Secure & Reliable', '🔗 Integrated & Flexible', '🎧 Ongoing Support'].map((badge) => {
                const [icon, ...rest] = badge.split(' ');
                return (
                  <div key={badge} className="flex flex-col items-center gap-2 text-[10.5px] font-bold text-text-2 text-center">
                    <span className="text-xl text-brand-purple">{icon}</span>
                    {rest.join(' ')}
                  </div>
                );
              })}
            </div>
          </div>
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

import { useState } from 'react';
import Link from 'next/link';
import { useAuth } from '@/lib/auth-context';
import { ApiError } from '@/lib/api';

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
          AI Automation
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

$content = @'
'use client';

import { useState } from 'react';
import Link from 'next/link';
import { api, ApiError } from '@/lib/api';

export default function ContactPage() {
  const [form, setForm] = useState({ name: '', email: '', company: '', subject: '', message: '', website: '' });
  const [status, setStatus] = useState<{ type: 'success' | 'error'; text: string } | null>(null);
  const [loading, setLoading] = useState(false);

  function update(key: keyof typeof form) {
    return (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => setForm((f) => ({ ...f, [key]: e.target.value }));
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setLoading(true);
    setStatus(null);
    try {
      await api.post('/contact', form);
      setStatus({ type: 'success', text: "Thanks — we've received your message and will be in touch shortly." });
      setForm({ name: '', email: '', company: '', subject: '', message: '', website: '' });
    } catch (err) {
      setStatus({ type: 'error', text: err instanceof ApiError ? err.message : 'Something went wrong.' });
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="min-h-screen flex items-center justify-center p-6">
      <div className="w-full max-w-[480px] glass-card p-9">
        <Link href="/" className="flex items-center justify-center gap-2 font-bold text-base mb-6">
          <span className="w-[22px] h-[22px] rounded-md bg-brand-gradient" />
          AI Automation
        </Link>
        <h2 className="text-xl font-bold text-center mb-1.5">Get in touch</h2>
        <p className="text-center text-sm text-text-2 mb-6">Tell us about your workflow and we&apos;ll get back to you.</p>

        {status && (
          <div className={`text-xs px-3.5 py-2.5 rounded-lg mb-4 ${status.type === 'success' ? 'bg-success/10 border border-success/30 text-success' : 'bg-danger/10 border border-danger/30 text-danger'}`}>
            {status.text}
          </div>
        )}

        <form onSubmit={handleSubmit}>
          <div className="mb-3.5">
            <label className="field-label">Your name</label>
            <input required className="field-input" value={form.name} onChange={update('name')} />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Email</label>
            <input type="email" required className="field-input" value={form.email} onChange={update('email')} />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Company (optional)</label>
            <input className="field-input" value={form.company} onChange={update('company')} />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Subject</label>
            <input required className="field-input" value={form.subject} onChange={update('subject')} />
          </div>
          <div className="mb-3.5">
            <label className="field-label">Message</label>
            <textarea required rows={4} className="field-input resize-y" value={form.message} onChange={update('message')} />
          </div>
          {/* Honeypot — hidden from real visitors, catches bots that fill every field blindly */}
          <div className="absolute -left-[9999px] opacity-0" aria-hidden="true">
            <label>Website</label>
            <input tabIndex={-1} autoComplete="off" value={form.website} onChange={update('website')} />
          </div>
          <button type="submit" disabled={loading} className="btn-primary w-full justify-center mt-1.5 disabled:opacity-60">
            {loading ? 'Sending…' : 'Send message'}
          </button>
        </form>
      </div>
    </div>
  );
}

'@
Set-Content -Path "frontend\app\contact\page.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\contact\page.tsx"

$content = @'
'use client';

import { useState } from 'react';
import Link from 'next/link';
import { useAuth } from '@/lib/auth-context';
import { ApiError } from '@/lib/api';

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
          <span className="w-5.5 h-5.5 w-[22px] h-[22px] rounded-md bg-brand-gradient" />
          AI Automation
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
import type { Metadata } from 'next';
import './globals.css';
import { AuthProvider } from '@/lib/auth-context';
import { ToastProvider } from '@/components/Toast';

export const metadata: Metadata = {
  title: 'AI Automation — Workflow Automation',
  description: 'AI-powered workflow automation platform.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>
        <ToastProvider>
          <AuthProvider>{children}</AuthProvider>
        </ToastProvider>
      </body>
    </html>
  );
}

'@
Set-Content -Path "frontend\app\layout.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\layout.tsx"

$content = @'
/**
 * API client for the AI Automation backend.
 *
 * Design decision: every page/component calls functions from this module,
 * never `fetch` directly. This mirrors the backend's own "routes never touch
 * repositories directly" rule — one place owns the HTTP details (base URL,
 * auth header injection, error shape), so a change to how errors are
 * formatted or how the token is stored happens in one file, not scattered
 * across every page that happens to call the API.
 */

const API_URL = process.env.NEXT_PUBLIC_API_URL || 'http://127.0.0.1:8000/api/v1';

export class ApiError extends Error {
  status: number;
  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

function getToken(): string | null {
  if (typeof window === 'undefined') return null; // SSR/build-time guard — no localStorage on the server
  return localStorage.getItem('fm_token');
}

export function setToken(token: string | null) {
  if (token) localStorage.setItem('fm_token', token);
  else localStorage.removeItem('fm_token');
}

export function getStoredUser<T = any>(): T | null {
  if (typeof window === 'undefined') return null;
  const raw = localStorage.getItem('fm_user');
  return raw ? JSON.parse(raw) : null;
}

export function setStoredUser(user: unknown | null) {
  if (user) localStorage.setItem('fm_user', JSON.stringify(user));
  else localStorage.removeItem('fm_user');
}

async function request<T>(path: string, options: RequestInit = {}): Promise<T> {
  const token = getToken();
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    ...(options.headers as Record<string, string> | undefined),
  };
  if (token) headers['Authorization'] = `Bearer ${token}`;

  const res = await fetch(`${API_URL}${path}`, { ...options, headers });

  let data: any = null;
  try {
    data = await res.json();
  } catch {
    // No body (e.g. 204 No Content) — not an error.
  }

  if (!res.ok) {
    const detail = data?.detail;
    const message = typeof detail === 'string' ? detail : Array.isArray(detail) ? detail.map((d: any) => d.msg).join(', ') : `Request failed (${res.status})`;
    throw new ApiError(message, res.status);
  }

  return data as T;
}

export const api = {
  get: <T>(path: string) => request<T>(path, { method: 'GET' }),
  post: <T>(path: string, body?: unknown) => request<T>(path, { method: 'POST', body: body ? JSON.stringify(body) : undefined }),
  patch: <T>(path: string, body?: unknown) => request<T>(path, { method: 'PATCH', body: body ? JSON.stringify(body) : undefined }),
  delete: <T>(path: string) => request<T>(path, { method: 'DELETE' }),
};

export async function checkHealth(): Promise<boolean> {
  try {
    const res = await fetch(API_URL.replace('/api/v1', '/health'));
    return res.ok;
  } catch {
    return false;
  }
}

'@
Set-Content -Path "frontend\lib\api.ts" -Value $content -Encoding utf8
Write-Host "Updated: frontend\lib\api.ts"

