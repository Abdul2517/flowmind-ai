'use client';

export default function Modal({ title, onClose, children }: { title: string; onClose: () => void; children: React.ReactNode }) {
  return (
    <div className="fixed inset-0 bg-black/60 flex items-center justify-center p-4 z-[100]" onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div role="dialog" aria-modal="true" aria-label={title} className="bg-[#12151F] border border-border rounded-2xl p-6 w-full max-w-[560px] max-h-[85vh] overflow-y-auto">
        <h3 className="text-base font-bold mb-4">{title}</h3>
        {children}
      </div>
    </div>
  );
}
