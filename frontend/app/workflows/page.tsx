'use client';

import { useEffect, useState, useCallback } from 'react';
import AppShell from '@/components/AppShell';
import Modal from '@/components/Modal';
import StatusPill from '@/components/StatusPill';
import { api, ApiError } from '@/lib/api';
import { WorkflowListItem, Execution } from '@/lib/types';
import { useToast } from '@/components/Toast';

export default function WorkflowsPage() {
  const { toast } = useToast();
  const [workflows, setWorkflows] = useState<WorkflowListItem[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [runningIds, setRunningIds] = useState<Set<string>>(new Set());
  const [logsModal, setLogsModal] = useState<{ workflowId: string; name: string } | null>(null);

  const load = useCallback(async () => {
    try {
      const wf = await api.get<WorkflowListItem[]>('/workflows');
      setWorkflows(wf);
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to load workflows', 'error');
    } finally {
      setLoaded(true);
    }
  }, [toast]);

  useEffect(() => { load(); }, [load]);

  async function trigger(workflowId: string) {
    setRunningIds((s) => new Set(s).add(workflowId));
    try {
      const exec = await api.post<Execution>(`/workflows/${workflowId}/executions`, { trigger_payload: {} });
      toast('Execution started — polling for result…');
      pollExecution(workflowId, exec.id);
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to trigger execution', 'error');
      setRunningIds((s) => { const n = new Set(s); n.delete(workflowId); return n; });
    }
  }

  async function pollExecution(workflowId: string, executionId: string, attempt = 0) {
    if (attempt > 15) {
      toast('Still running — check Logs manually', 'error');
      setRunningIds((s) => { const n = new Set(s); n.delete(workflowId); return n; });
      return;
    }
    try {
      const result = await api.get<Execution>(`/workflows/${workflowId}/executions/${executionId}`);
      if (result.status === 'pending' || result.status === 'running') {
        setTimeout(() => pollExecution(workflowId, executionId, attempt + 1), 1500);
        return;
      }
      if (result.status === 'success') toast('Execution completed successfully ✓');
      else toast(`Execution failed: ${result.error_message || 'unknown error'}`, 'error');
      setRunningIds((s) => { const n = new Set(s); n.delete(workflowId); return n; });
      load();
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to poll execution', 'error');
      setRunningIds((s) => { const n = new Set(s); n.delete(workflowId); return n; });
    }
  }

  return (
    <AppShell>
      <h1 className="text-lg font-bold mb-6">Workflows</h1>
      {!loaded ? (
        <div className="text-sm text-text-2 py-10 text-center">Loading…</div>
      ) : workflows.length === 0 ? (
        <div className="text-sm text-text-2 py-10 text-center glass-card">No workflows yet.</div>
      ) : (
        <div className="glass-card overflow-hidden">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-[11px] uppercase text-text-3 border-b border-border">
                <th className="px-4 py-3 font-semibold">Name</th>
                <th className="px-4 py-3 font-semibold">Status</th>
                <th className="px-4 py-3 font-semibold">Created</th>
                <th className="px-4 py-3 font-semibold"></th>
              </tr>
            </thead>
            <tbody>
              {workflows.map((w) => (
                <tr key={w.id} className="border-b border-border last:border-0">
                  <td className="px-4 py-3 text-text-1 font-medium">{w.name}</td>
                  <td className="px-4 py-3"><StatusPill status={w.status} /></td>
                  <td className="px-4 py-3 text-text-2">{new Date(w.created_at).toLocaleDateString()}</td>
                  <td className="px-4 py-3">
                    <button
                      onClick={() => trigger(w.id)}
                      disabled={runningIds.has(w.id)}
                      className="text-[11.5px] font-bold text-brand-blue disabled:opacity-50 mr-4"
                    >
                      {runningIds.has(w.id) ? 'Running…' : '▶ Run'}
                    </button>
                    <button onClick={() => setLogsModal({ workflowId: w.id, name: w.name })} className="text-[11.5px] font-bold text-brand-blue">
                      Logs
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {logsModal && <ExecutionLogsModal workflowId={logsModal.workflowId} name={logsModal.name} onClose={() => setLogsModal(null)} />}
    </AppShell>
  );
}

function ExecutionLogsModal({ workflowId, name, onClose }: { workflowId: string; name: string; onClose: () => void }) {
  const { toast } = useToast();
  const [execs, setExecs] = useState<Execution[] | null>(null);

  useEffect(() => {
    api
      .get<Execution[]>(`/workflows/${workflowId}/executions`)
      .then(setExecs)
      .catch((err) => toast(err instanceof ApiError ? err.message : 'Failed to load executions', 'error'));
  }, [workflowId, toast]);

  return (
    <Modal title={`${name} — Execution history`} onClose={onClose}>
      {execs === null ? (
        <div className="text-sm text-text-2 py-6 text-center">Loading…</div>
      ) : execs.length === 0 ? (
        <div className="text-sm text-text-2 py-6 text-center">No executions yet.</div>
      ) : (
        <div className="flex flex-col">
          {execs.map((e) => (
            <div key={e.id} className="border-b border-border last:border-0 py-2.5">
              <div className="flex justify-between text-xs">
                <span className="font-semibold">
                  {e.status.toUpperCase()} {e.duration_ms != null && `· ${e.duration_ms}ms`}
                </span>
                <span className="text-text-2">{new Date(e.created_at).toLocaleTimeString()}</span>
              </div>
              {e.error_message && <div className="text-[11px] text-danger mt-1">{e.error_message}</div>}
            </div>
          ))}
        </div>
      )}
      <button onClick={onClose} className="btn-ghost w-full justify-center mt-5">
        Close
      </button>
    </Modal>
  );
}
