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
            <input type="password" required className="field-input" value={password} onChange={(e) => setPassword(e.target.value)} placeholder="â€¢â€¢â€¢â€¢â€¢â€¢â€¢â€¢" />
          </div>
          <button type="submit" disabled={loading} className="btn-primary w-full justify-center mt-1.5 disabled:opacity-60">
            {loading ? 'Logging inâ€¦' : 'Log in'}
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

