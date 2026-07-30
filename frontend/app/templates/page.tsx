'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import AppShell from '@/components/AppShell';
import { api, ApiError } from '@/lib/api';
import { Template, Workflow } from '@/lib/types';
import { useToast } from '@/components/Toast';

export default function TemplatesPage() {
  const { toast } = useToast();
  const router = useRouter();
  const [templates, setTemplates] = useState<Template[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [creatingId, setCreatingId] = useState<string | null>(null);

  useEffect(() => {
    api
      .get<Template[]>('/templates')
      .then(setTemplates)
      .catch((err) => toast(err instanceof ApiError ? err.message : 'Failed to load templates', 'error'))
      .finally(() => setLoaded(true));
  }, [toast]);

  async function useTemplate(t: Template) {
    setCreatingId(t.id);
    try {
      const workflow = await api.post<Workflow>('/workflows', {
        name: `${t.name} — ${new Date().toLocaleDateString()}`,
        template_id: t.id,
      });
      toast(`Workflow created: ${workflow.name}`);
      router.push('/workflows');
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to create workflow', 'error');
    } finally {
      setCreatingId(null);
    }
  }

  return (
    <AppShell>
      <h1 className="text-lg font-bold mb-6">Templates</h1>
      {!loaded ? (
        <div className="text-sm text-text-2 py-10 text-center">Loading…</div>
      ) : (
        <div className="grid md:grid-cols-3 gap-4">
          {templates.map((t) => (
            <div key={t.id} className="glass-card p-5">
              <span className="inline-block text-[10.5px] font-bold text-brand-blue bg-brand-blue/12 px-2.5 py-1 rounded-md mb-3">
                {t.category.replace('_', ' ')}
              </span>
              <h4 className="text-sm font-bold mb-2">{t.name}</h4>
              <p className="text-xs text-text-2 leading-relaxed mb-4">{t.description}</p>
              <button
                onClick={() => useTemplate(t)}
                disabled={creatingId === t.id}
                className="text-xs font-bold text-text-1 bg-panel-2 border border-border px-3 py-1.5 rounded-md disabled:opacity-60"
              >
                {creatingId === t.id ? 'Creating…' : 'Use template →'}
              </button>
            </div>
          ))}
        </div>
      )}
    </AppShell>
  );
}
