'use client';

import { FormEvent, useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import AppShell from '@/components/AppShell';
import Modal from '@/components/Modal';
import StatusPill from '@/components/StatusPill';
import { api, ApiError } from '@/lib/api';
import { Execution, ExecutionDetail, Workflow, WorkflowListItem } from '@/lib/types';
import { useToast } from '@/components/Toast';

const POLL_MS = 1500;
const MAX_POLLS = 60;

const SAMPLE: Record<string, string> = {
  company: 'Example Dental Group (made up)',
  message: 'We run three clinics and want an assistant that answers booking questions on our website. We hope to start next month. Can you help?',
  ideal_customer: 'Healthcare businesses with several locations that need help with customer enquiries.',
};

const STEP_NAMES: Record<string, string> = {
  trigger_manual: 'Lead submitted',
  ai_prompt: 'AI review',
  condition: 'Rule check',
  database_write: 'Save record',
};

// Postgres JSONB doesn't keep key order, so set the display order here.
const RESULT_ORDER = ['score', 'summary', 'reason', 'next_step', 'reply_draft'];
const orderOf = (key: string) => { const i = RESULT_ORDER.indexOf(key); return i === -1 ? RESULT_ORDER.length : i; };

const isFinished = (e: Execution) => e.status !== 'pending' && e.status !== 'running';
const toLabel = (key: string) => { const text = key.replace(/_/g, ' '); return text.charAt(0).toUpperCase() + text.slice(1); };
const toMessage = (err: unknown, fallback: string) => (err instanceof ApiError ? err.message : fallback);

function getInputKeys(workflow: Workflow): string[] {
  const keys = workflow.nodes.flatMap((n) => (Array.isArray(n.config.input_keys) ? n.config.input_keys : []));
  return Array.from(new Set(keys.filter((k): k is string => typeof k === 'string')));
}

export default function WorkflowsPage() {
  const { toast } = useToast();
  const [workflows, setWorkflows] = useState<WorkflowListItem[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [openingId, setOpeningId] = useState<string | null>(null);
  const [runTarget, setRunTarget] = useState<Workflow | null>(null);
  const [historyTarget, setHistoryTarget] = useState<WorkflowListItem | null>(null);

  const load = useCallback(async () => {
    try {
      setWorkflows(await api.get<WorkflowListItem[]>('/workflows'));
    } catch (err) {
      toast(toMessage(err, 'Could not load workflows.'), 'error');
    } finally {
      setLoaded(true);
    }
  }, [toast]);

  useEffect(() => { load(); }, [load]);

  async function openRun(id: string) {
    setOpeningId(id);
    try {
      setRunTarget(await api.get<Workflow>(`/workflows/${id}`));
    } catch (err) {
      toast(toMessage(err, 'Could not open the workflow.'), 'error');
    } finally {
      setOpeningId(null);
    }
  }

  return (
    <AppShell>
      <h1 className="text-lg font-bold mb-6">Workflows</h1>
      {!loaded ? (
        <p className="text-sm text-text-2 py-10 text-center">Loading…</p>
      ) : workflows.length === 0 ? (
        <p className="text-sm text-text-2 py-10 text-center glass-card">
          No workflows yet. <Link href="/templates" className="text-brand-blue font-semibold">Choose a template</Link> to start.
        </p>
      ) : (
        <ul className="glass-card divide-y divide-border">
          {workflows.map((w) => (
            <li key={w.id} className="p-4 flex flex-wrap items-center justify-between gap-3">
              <div className="min-w-0">
                <p className="text-sm font-medium break-words">{w.name}</p>
                <p className="text-xs text-text-2 mt-1">Created {new Date(w.created_at).toLocaleDateString()}</p>
              </div>
              <div className="flex gap-2">
                <button type="button" onClick={() => openRun(w.id)} disabled={openingId === w.id} className="btn-primary disabled:opacity-60">
                  {openingId === w.id ? 'Opening…' : 'Run'}
                </button>
                <button type="button" onClick={() => setHistoryTarget(w)} className="btn-ghost">History</button>
              </div>
            </li>
          ))}
        </ul>
      )}
      {runTarget && <RunModal workflow={runTarget} onClose={() => setRunTarget(null)} />}
      {historyTarget && <HistoryModal workflow={historyTarget} onClose={() => setHistoryTarget(null)} />}
    </AppShell>
  );
}

function RunModal({ workflow, onClose }: { workflow: Workflow; onClose: () => void }) {
  const keys = getInputKeys(workflow);
  const [values, setValues] = useState<Record<string, string>>({});
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState('');
  const [runId, setRunId] = useState<string | null>(null);

  async function submit(e: FormEvent) {
    e.preventDefault();
    setError('');
    setSubmitting(true);
    try {
      const run = await api.post<Execution>(`/workflows/${workflow.id}/executions`, { trigger_payload: values });
      setRunId(run.id);
    } catch (err) {
      setError(toMessage(err, 'Could not start the workflow. Check your connection and try again.'));
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <Modal title={workflow.name} onClose={onClose}>
      {runId ? (
        <>
          <RunResult workflowId={workflow.id} runId={runId} />
          <div className="flex gap-2 mt-5">
            <button type="button" onClick={() => setRunId(null)} className="btn-ghost">Run again</button>
            <button type="button" onClick={onClose} className="btn-primary">Done</button>
          </div>
        </>
      ) : (
        <form onSubmit={submit}>
          {keys.length > 0 && <p className="text-xs text-text-2 mb-4">Use made-up details. Don&apos;t enter real customer data.</p>}
          {keys.map((key) => (
            <div key={key} className="mb-3.5">
              <label htmlFor={`input-${key}`} className="field-label">{toLabel(key)}</label>
              <textarea
                id={`input-${key}`}
                required
                maxLength={4000}
                rows={key === 'company' ? 1 : 3}
                className="field-input"
                value={values[key] || ''}
                onChange={(e) => setValues((v) => ({ ...v, [key]: e.target.value }))}
              />
            </div>
          ))}
          {error && <p role="alert" className="text-sm text-danger mb-3">{error}</p>}
          <div className="flex flex-wrap gap-2">
            <button type="submit" disabled={submitting} className="btn-primary disabled:opacity-60">
              {submitting ? 'Running…' : 'Run workflow'}
            </button>
            {keys.some((k) => SAMPLE[k]) && (
              <button
                type="button"
                disabled={submitting}
                onClick={() => setValues(Object.fromEntries(keys.map((k) => [k, SAMPLE[k] || ''])))}
                className="btn-ghost"
              >
                Use sample lead
              </button>
            )}
            <button type="button" onClick={onClose} className="btn-ghost">Cancel</button>
          </div>
        </form>
      )}
    </Modal>
  );
}

function RunResult({ workflowId, runId }: { workflowId: string; runId: string }) {
  const [run, setRun] = useState<ExecutionDetail | null>(null);
  const [error, setError] = useState('');

  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;

    async function poll(attempt: number) {
      try {
        const next = await api.get<ExecutionDetail>(`/workflows/${workflowId}/executions/${runId}`);
        if (stopped) return;
        setRun(next);
        if (isFinished(next)) return;
        if (attempt >= MAX_POLLS) {
          setError('This run is taking longer than expected. Check History later.');
          return;
        }
        timer = setTimeout(() => poll(attempt + 1), POLL_MS);
      } catch (err) {
        if (!stopped) setError(toMessage(err, 'Could not load the result. Check History later.'));
      }
    }

    setRun(null);
    setError('');
    poll(0);
    return () => { stopped = true; clearTimeout(timer); };
  }, [workflowId, runId]);

  if (!run) return <p role="status" className={`text-sm ${error ? 'text-danger' : 'text-text-2'}`}>{error || 'Loading the result…'}</p>;

  const ai = run.logs.find((log) => log.node_type === 'ai_prompt' && log.status === 'success')?.output_data;
  const saved = run.logs.some((log) => log.node_type === 'database_write' && log.status === 'success');

  return (
    <div aria-live="polite">
      <StatusPill status={run.status} />
      {!isFinished(run) && !error && <p className="text-sm text-text-2 mt-3">Running…</p>}
      {error && <p className="text-sm text-danger mt-3">{error}</p>}
      {run.status === 'failed' && <p className="text-sm text-danger mt-3">{run.error_message || 'The run failed.'}</p>}

      {ai && (
        <dl className="mt-4 space-y-3">
          {Object.entries(ai).sort(([a], [b]) => orderOf(a) - orderOf(b)).map(([key, value]) => (
            <div key={key}>
              <dt className="text-xs text-text-2">{toLabel(key)}</dt>
              <dd className={key === 'score' ? 'text-3xl font-bold' : 'text-sm leading-relaxed whitespace-pre-wrap break-words'}>
                {key === 'score' ? `${value}/100` : typeof value === 'string' ? value : JSON.stringify(value)}
              </dd>
            </div>
          ))}
        </dl>
      )}
      {run.status === 'success' && (
        <p className="text-sm mt-4">{saved ? 'Saved as a qualified lead.' : run.error_message || 'Finished.'}</p>
      )}

      {run.logs.length > 0 && (
        <>
          <h4 className="text-sm font-bold mt-6 mb-2">Steps</h4>
          <ol className="divide-y divide-border">
            {run.logs.map((log) => (
              <li key={log.id} className="py-2.5 flex items-center justify-between gap-3 text-sm">
                <span>
                  {STEP_NAMES[log.node_type] || toLabel(log.node_type)}
                  {log.duration_ms != null && <span className="text-xs text-text-2"> ({log.duration_ms} ms)</span>}
                </span>
                <StatusPill status={log.status} />
              </li>
            ))}
          </ol>
        </>
      )}
    </div>
  );
}

function HistoryModal({ workflow, onClose }: { workflow: WorkflowListItem; onClose: () => void }) {
  const [runs, setRuns] = useState<Execution[] | null>(null);
  const [error, setError] = useState('');
  const [selected, setSelected] = useState<string | null>(null);

  useEffect(() => {
    api
      .get<Execution[]>(`/workflows/${workflow.id}/executions`)
      .then(setRuns)
      .catch((err) => setError(toMessage(err, 'Could not load the run history.')));
  }, [workflow.id]);

  return (
    <Modal title={`${workflow.name}: run history`} onClose={onClose}>
      {selected ? (
        <RunResult workflowId={workflow.id} runId={selected} />
      ) : error ? (
        <p role="alert" className="text-sm text-danger">{error}</p>
      ) : runs === null ? (
        <p className="text-sm text-text-2">Loading…</p>
      ) : runs.length === 0 ? (
        <p className="text-sm text-text-2">No runs yet.</p>
      ) : (
        <ul className="divide-y divide-border">
          {runs.map((run) => (
            <li key={run.id}>
              <button type="button" onClick={() => setSelected(run.id)} className="w-full py-3 flex items-center justify-between gap-3 text-left text-sm">
                <span>{new Date(run.created_at).toLocaleString()}</span>
                <StatusPill status={run.status} />
              </button>
            </li>
          ))}
        </ul>
      )}
      <div className="flex gap-2 mt-5">
        {selected && <button type="button" onClick={() => setSelected(null)} className="btn-ghost">Back</button>}
        <button type="button" onClick={onClose} className="btn-primary">Close</button>
      </div>
    </Modal>
  );
}
