const COLORS: Record<string, string> = {
  success: 'text-success bg-success/12',
  active: 'text-success bg-success/12',
  resolved: 'text-success bg-success/12',
  pending: 'text-brand-blue bg-brand-blue/12',
  running: 'text-brand-blue bg-brand-blue/12',
  new: 'text-brand-blue bg-brand-blue/12',
  in_progress: 'text-brand-blue bg-brand-blue/12',
  failed: 'text-danger bg-danger/12',
  spam: 'text-danger bg-danger/12',
  draft: 'text-text-2 bg-panel-2',
  paused: 'text-warning bg-warning/12',
  archived: 'text-text-3 bg-panel-2',
};

export default function StatusPill({ status }: { status: string }) {
  return <span className={`status-pill ${COLORS[status] || 'text-text-2 bg-panel-2'}`}>{status.replace('_', ' ')}</span>;
}
