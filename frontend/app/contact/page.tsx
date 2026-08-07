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
      setStatus({ type: 'success', text: "Thanks â€” we've received your message and will be in touch shortly." });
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
          {/* Honeypot â€” hidden from real visitors, catches bots that fill every field blindly */}
          <div className="absolute -left-[9999px] opacity-0" aria-hidden="true">
            <label>Website</label>
            <input tabIndex={-1} autoComplete="off" value={form.website} onChange={update('website')} />
          </div>
          <button type="submit" disabled={loading} className="btn-primary w-full justify-center mt-1.5 disabled:opacity-60">
            {loading ? 'Sendingâ€¦' : 'Send message'}
          </button>
        </form>
      </div>
    </div>
  );
}

