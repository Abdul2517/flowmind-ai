'use client';

import { useEffect, useState } from 'react';
import AppShell from '@/components/AppShell';
import Modal from '@/components/Modal';
import StatusPill from '@/components/StatusPill';
import { api, ApiError } from '@/lib/api';
import { Member, UserRole } from '@/lib/types';
import { useToast } from '@/components/Toast';

export default function TeamPage() {
  const { toast } = useToast();
  const [members, setMembers] = useState<Member[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [showInvite, setShowInvite] = useState(false);

  async function load() {
    try {
      setMembers(await api.get<Member[]>('/organizations/members'));
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to load team', 'error');
    } finally {
      setLoaded(true);
    }
  }

  useEffect(() => { load(); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <AppShell>
      <div className="flex items-center justify-between mb-6">
        <h1 className="text-lg font-bold">Team</h1>
        <button onClick={() => setShowInvite(true)} className="text-xs font-bold text-text-1 bg-panel-2 border border-border px-3.5 py-2 rounded-lg">
          + Invite member
        </button>
      </div>

      {!loaded ? (
        <div className="text-sm text-text-2 py-10 text-center">Loading…</div>
      ) : (
        <div className="glass-card overflow-hidden">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-[11px] uppercase text-text-3 border-b border-border">
                <th className="px-4 py-3 font-semibold">Name</th>
                <th className="px-4 py-3 font-semibold">Email</th>
                <th className="px-4 py-3 font-semibold">Role</th>
                <th className="px-4 py-3 font-semibold">Status</th>
              </tr>
            </thead>
            <tbody>
              {members.map((m) => (
                <tr key={m.id} className="border-b border-border last:border-0">
                  <td className="px-4 py-3 text-text-1 font-medium">{m.full_name}</td>
                  <td className="px-4 py-3 text-text-2">{m.email}</td>
                  <td className="px-4 py-3 font-mono text-[11px] uppercase">{m.role}</td>
                  <td className="px-4 py-3"><StatusPill status={m.is_active ? 'active' : 'failed'} /></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {showInvite && <InviteModal onClose={() => setShowInvite(false)} onInvited={load} />}
    </AppShell>
  );
}

function InviteModal({ onClose, onInvited }: { onClose: () => void; onInvited: () => void }) {
  const { toast } = useToast();
  const [form, setForm] = useState({ full_name: '', email: '', temporary_password: '', role: 'employee' as UserRole });
  const [loading, setLoading] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setLoading(true);
    try {
      await api.post('/organizations/members', form);
      toast('Team member invited');
      onInvited();
      onClose();
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to invite member', 'error');
    } finally {
      setLoading(false);
    }
  }

  return (
    <Modal title="Invite team member" onClose={onClose}>
      <form onSubmit={submit}>
        <div className="mb-3.5">
          <label className="field-label">Full name</label>
          <input required className="field-input" value={form.full_name} onChange={(e) => setForm((f) => ({ ...f, full_name: e.target.value }))} />
        </div>
        <div className="mb-3.5">
          <label className="field-label">Email</label>
          <input type="email" required className="field-input" value={form.email} onChange={(e) => setForm((f) => ({ ...f, email: e.target.value }))} />
        </div>
        <div className="mb-3.5">
          <label className="field-label">Temporary password</label>
          <input type="password" required minLength={8} className="field-input" value={form.temporary_password} onChange={(e) => setForm((f) => ({ ...f, temporary_password: e.target.value }))} />
        </div>
        <div className="mb-4">
          <label className="field-label">Role</label>
          <select className="field-input" value={form.role} onChange={(e) => setForm((f) => ({ ...f, role: e.target.value as UserRole }))}>
            <option value="employee">Employee</option>
            <option value="manager">Manager</option>
            <option value="viewer">Viewer</option>
            <option value="admin">Admin</option>
          </select>
        </div>
        <button type="submit" disabled={loading} className="btn-primary w-full justify-center disabled:opacity-60">
          {loading ? 'Sending…' : 'Send invite'}
        </button>
      </form>
    </Modal>
  );
}
