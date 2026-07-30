'use client';

import { createContext, useCallback, useContext, useState, ReactNode } from 'react';

interface Toast { id: number; message: string; type: 'success' | 'error'; }
interface ToastContextValue { toast: (message: string, type?: 'success' | 'error') => void; }

const ToastContext = createContext<ToastContextValue | null>(null);

export function ToastProvider({ children }: { children: ReactNode }) {
  const [toasts, setToasts] = useState<Toast[]>([]);

  const toast = useCallback((message: string, type: 'success' | 'error' = 'success') => {
    const id = Date.now() + Math.random();
    setToasts((t) => [...t, { id, message, type }]);
    setTimeout(() => setToasts((t) => t.filter((x) => x.id !== id)), 4000);
  }, []);

  return (
    <ToastContext.Provider value={{ toast }}>
      {children}
      <div className="fixed bottom-6 right-6 flex flex-col gap-2 z-[200]">
        {toasts.map((t) => (
          <div
            key={t.id}
            className={`glass-card px-4.5 py-3 text-sm shadow-lg ${t.type === 'error' ? 'border-danger/40 text-danger' : 'border-success/40 text-success'}`}
          >
            {t.message}
          </div>
        ))}
      </div>
    </ToastContext.Provider>
  );
}

export function useToast() {
  const ctx = useContext(ToastContext);
  if (!ctx) throw new Error('useToast must be used within ToastProvider');
  return ctx;
}
