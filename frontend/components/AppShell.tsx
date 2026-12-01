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
    <div className="min-h-screen md:grid md:grid-cols-[220px,1fr]">
      <aside className="bg-[#0B0D14] border-b md:border-b-0 md:border-r border-border p-4 md:p-5 flex flex-col">
        <div className="flex items-center gap-2 font-bold text-base mb-3 md:mb-7 px-1.5">
          <span className="w-[22px] h-[22px] rounded-md bg-brand-gradient" />
          FlowMind AI
        </div>
        <nav className="flex md:flex-col gap-0.5 overflow-x-auto">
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
        <div className="mt-3 md:mt-auto pt-3.5 border-t border-border">
          <div className="text-sm font-semibold">{user.full_name}</div>
          <div className="text-[11px] text-text-3 capitalize">{user.role}</div>
          <button onClick={logout} className="text-xs text-danger mt-2.5">
            Log out
          </button>
        </div>
      </aside>
      <main className="p-4 md:p-8 min-w-0 overflow-y-auto">{children}</main>
    </div>
  );
}

