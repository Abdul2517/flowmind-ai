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

  // Access tokens expire. Send the user back to the login page instead of leaving
  // them on a page where every request fails.
  if (res.status === 401 && token && !path.startsWith('/auth/login')) {
    setToken(null);
    setStoredUser(null);
    window.location.href = '/login';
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

