'use client';

/**
 * Auth context.
 *
 * Design decision: React Context (not a global store library like Zustand)
 * because the state here is genuinely simple — one user object, one loading
 * flag. Pulling in a state management library for this would be solving a
 * problem this app doesn't have yet; Context is the right-sized tool for
 * "a handful of components need the same piece of state."
 */

import { createContext, useContext, useEffect, useState, ReactNode } from 'react';
import { useRouter } from 'next/navigation';
import { api, setToken, setStoredUser, getStoredUser } from './api';
import { User } from './types';

interface AuthContextValue {
  user: User | null;
  loading: boolean;
  login: (email: string, password: string) => Promise<void>;
  register: (data: { email: string; password: string; full_name: string; organization_name: string }) => Promise<void>;
  logout: () => void;
}

const AuthContext = createContext<AuthContextValue | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [loading, setLoading] = useState(true);
  const router = useRouter();

  useEffect(() => {
    const stored = getStoredUser<User>();
    if (stored) setUser(stored);
    setLoading(false);
  }, []);

  async function login(email: string, password: string) {
    const tokens = await api.post<{ access_token: string; refresh_token: string }>('/auth/login', { email, password });
    setToken(tokens.access_token);
    const me = await api.get<User>('/auth/me');
    setUser(me);
    setStoredUser(me);
    router.push('/dashboard');
  }

  async function register(data: { email: string; password: string; full_name: string; organization_name: string }) {
    await api.post('/auth/register', data);
    await login(data.email, data.password);
  }

  function logout() {
    setToken(null);
    setStoredUser(null);
    setUser(null);
    router.push('/login');
  }

  return <AuthContext.Provider value={{ user, loading, login, register, logout }}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used within AuthProvider');
  return ctx;
}
