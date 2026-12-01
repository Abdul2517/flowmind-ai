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
          FlowMind AI
        </div>
        <h2 className="text-xl font-bold text-center mb-1.5">Create your workspace</h2>
        <p className="text-center text-sm text-text-2 mb-6">This is a demo. Don&apos;t enter real customer data.</p>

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

