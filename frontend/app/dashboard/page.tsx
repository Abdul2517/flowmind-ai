'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import AppShell from '@/components/AppShell';
import { api, ApiError } from '@/lib/api';
import { WorkflowListItem, Member, Execution } from '@/lib/types';
import { useToast } from '@/components/Toast';
import StatusPill from '@/components/StatusPill';

export default function DashboardPage() {
  const { toast } = useToast();
  const [workflows, setWorkflows] = useState<WorkflowListItem[]>([]);
  const [memberCount, setMemberCount] = useState<number | null>(null);
  const [execTotal, setExecTotal] = useState<number | null>(null);
  const [execSuccessPct, setExecSuccessPct] = useState<string>('—');
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    (async () => {
      try {
        const [wf, members] = await Promise.all([
          api.get<WorkflowListItem[]>('/workflows'),
          api.get<Member[]>('/organizations/members'),
        ]);
        setWorkflows(wf);
        setMemberCount(members.length);

        let total = 0;
        let success = 0;
        for (const w of wf.slice(0, 5)) {
          try {
            const execs = await api.get<Execution[]>(`/workflows/${w.id}/executions`);
            total += execs.length;
            success += execs.filter((e) => e.status === 'success').length;
          } catch {
            // A single workflow's execution history failing to load shouldn't block the whole dashboard.
          }
        }
        setExecTotal(total);
        setExecSuccessPct(total ? `${Math.round((success / total) * 100)}%` : '—');
      } catch (err) {
        toast(err instanceof ApiError ? err.message : 'Failed to load dashboard', 'error');
      } finally {
        setLoaded(true);
      }
    })();
  }, [toast]);

  return (
    <AppShell>
      <h1 className="text-lg font-bold mb-6">Dashboard</h1>

      <div className="grid grid-cols-2 md:grid-cols-4 gap-4 mb-7">
        <MetricCard label="Active workflows" value={workflows.length} />
        <MetricCard label="Total executions" value={execTotal ?? '—'} />
        <MetricCard label="Success rate" value={execSuccessPct} />
        <MetricCard label="Team members" value={memberCount ?? '—'} />
      </div>

      <h3 className="text-sm font-semibold mb-3">Recent workflows</h3>
      {!loaded ? (
        <div className="text-sm text-text-2 py-10 text-center">Loading…</div>
      ) : workflows.length === 0 ? (
        <div className="text-sm text-text-2 py-10 text-center glass-card">
          No workflows yet.{' '}
          <Link href="/templates" className="text-brand-blue font-semibold">
            Create your first one
          </Link>
          .
        </div>
      ) : (
        <div className="glass-card overflow-hidden">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-[11px] uppercase text-text-3 border-b border-border">
                <th className="px-4 py-3 font-semibold">Name</th>
                <th className="px-4 py-3 font-semibold">Status</th>
                <th className="px-4 py-3 font-semibold">Created</th>
              </tr>
            </thead>
            <tbody>
              {workflows.slice(0, 5).map((w) => (
                <tr key={w.id} className="border-b border-border last:border-0">
                  <td className="px-4 py-3 text-text-1 font-medium">{w.name}</td>
                  <td className="px-4 py-3"><StatusPill status={w.status} /></td>
                  <td className="px-4 py-3 text-text-2">{new Date(w.created_at).toLocaleDateString()}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </AppShell>
  );
}

function MetricCard({ label, value }: { label: string; value: string | number }) {
  return (
    <div className="glass-card p-4.5">
      <div className="text-xs text-text-2 mb-2">{label}</div>
      <div className="text-2xl font-bold">{value}</div>
    </div>
  );
}
