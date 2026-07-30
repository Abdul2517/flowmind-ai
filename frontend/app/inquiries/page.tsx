'use client';

import { useEffect, useState } from 'react';
import AppShell from '@/components/AppShell';
import StatusPill from '@/components/StatusPill';
import { api, ApiError } from '@/lib/api';
import { Inquiry, InquiryStatus } from '@/lib/types';
import { useToast } from '@/components/Toast';

export default function InquiriesPage() {
  const { toast } = useToast();
  const [inquiries, setInquiries] = useState<Inquiry[]>([]);
  const [loaded, setLoaded] = useState(false);

  async function load() {
    try {
      setInquiries(await api.get<Inquiry[]>('/contact'));
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to load inquiries', 'error');
    } finally {
      setLoaded(true);
    }
  }

  useEffect(() => { load(); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  async function updateStatus(id: string, status: InquiryStatus) {
    try {
      await api.patch(`/contact/${id}`, { status });
      toast('Inquiry updated');
      load();
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'Failed to update inquiry', 'error');
    }
  }

  return (
    <AppShell>
      <div className="flex items-center justify-between mb-6 flex-wrap gap-2">
        <h1 className="text-lg font-bold">Contact Inquiries</h1>
        <span className="text-xs text-text-2">
          Visitors reach you via <code className="font-mono">/contact</code> — no account needed on their end.
        </span>
      </div>

      {!loaded ? (
        <div className="text-sm text-text-2 py-10 text-center">Loading…</div>
      ) : inquiries.length === 0 ? (
        <div className="text-sm text-text-2 py-10 text-center glass-card">No inquiries yet — share your /contact page to start receiving them.</div>
      ) : (
        <div className="glass-card overflow-hidden">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-[11px] uppercase text-text-3 border-b border-border">
                <th className="px-4 py-3 font-semibold">From</th>
                <th className="px-4 py-3 font-semibold">Subject</th>
                <th className="px-4 py-3 font-semibold">Status</th>
                <th className="px-4 py-3 font-semibold">Received</th>
                <th className="px-4 py-3 font-semibold"></th>
              </tr>
            </thead>
            <tbody>
              {inquiries.map((i) => (
                <tr key={i.id} className="border-b border-border last:border-0 align-top">
                  <td className="px-4 py-3 text-text-1 font-medium">
                    {i.name}
                    <div className="text-[11px] text-text-3 font-normal">{i.email}{i.company && ` · ${i.company}`}</div>
                  </td>
                  <td className="px-4 py-3">
                    {i.subject}
                    <div className="text-[11px] text-text-3">{i.message.slice(0, 60)}{i.message.length > 60 && '…'}</div>
                  </td>
                  <td className="px-4 py-3"><StatusPill status={i.status} /></td>
                  <td className="px-4 py-3 text-text-2">{new Date(i.created_at).toLocaleDateString()}</td>
                  <td className="px-4 py-3 whitespace-nowrap">
                    {i.status !== 'resolved' && (
                      <button onClick={() => updateStatus(i.id, 'resolved')} className="text-[11.5px] font-bold text-brand-blue mr-3">
                        Mark resolved
                      </button>
                    )}
                    {i.status === 'new' && (
                      <button onClick={() => updateStatus(i.id, 'in_progress')} className="text-[11.5px] font-bold text-brand-blue">
                        In progress
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </AppShell>
  );
}
