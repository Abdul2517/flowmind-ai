import Link from 'next/link';

const inputs = [
  { icon: '📋', label: 'Form / Request Submitted' },
  { icon: '✉', label: 'Email Received' },
  { icon: '🗄', label: 'Data Entry / Upload' },
  { icon: '💬', label: 'Customer Message' },
];
const outputs = [
  { icon: '✓', label: 'Task Assigned Automatically' },
  { icon: '🔔', label: 'Instant Notifications' },
  { icon: '📊', label: 'Data Updated & Reports Generated' },
  { icon: '✓', label: 'Process Completed Successfully' },
];
const benefits = [
  { icon: '⏱', title: 'Save Time', body: 'Automate repetitive tasks and save valuable time.' },
  { icon: '💲', title: 'Reduce Costs', body: 'Minimize manual work and operational expenses.' },
  { icon: '📈', title: 'Increase Productivity', body: 'Empower your team to focus on high-impact work.' },
  { icon: '🛡', title: 'Improve Accuracy', body: 'Reduce human errors and ensure consistent outcomes.' },
  { icon: '⚡', title: 'Scale Effortlessly', body: 'Build scalable workflows that grow with your business.' },
];
const process = [
  { num: '01', icon: '🔍', title: 'DISCOVER', body: 'We analyze your processes and identify automation opportunities.' },
  { num: '02', icon: '⚙', title: 'DESIGN', body: 'We design custom workflows tailored to your business needs.' },
  { num: '03', icon: '💻', title: 'BUILD', body: 'We build and integrate automations with your tools and systems.' },
  { num: '04', icon: '▶', title: 'DEPLOY', body: 'We test thoroughly and deploy the workflow seamlessly.' },
  { num: '05', icon: '📊', title: 'OPTIMIZE', body: 'We monitor, analyze, and continuously improve for better results.' },
];

export default function HomePage() {
  return (
    <div className="min-h-screen p-6 md:p-10">
      <div className="max-w-[1260px] mx-auto">
        <div
          className="relative overflow-hidden rounded-[26px] border border-border p-8 md:p-14 shadow-[0_40px_100px_-30px_rgba(0,0,0,0.6)]"
          style={{
            background:
              'radial-gradient(ellipse 900px 500px at 15% 0%, rgba(94,143,255,0.13), transparent 60%), radial-gradient(ellipse 700px 500px at 100% 30%, rgba(155,109,255,0.10), transparent 60%), linear-gradient(180deg, #0C0E16 0%, #08090E 100%)',
          }}
        >
          {/* NAV */}
          <nav className="relative z-10 flex items-center justify-between mb-14">
            <div className="flex items-center gap-2 font-bold text-base">
              <span className="w-6 h-6 rounded-md bg-brand-gradient" />
              FlowMind AI
            </div>
            <div className="flex items-center gap-3">
              <Link href="/login" className="text-sm font-semibold text-text-2 hover:text-text-1 px-3">
                Log in
              </Link>
              <Link href="/register" className="btn-primary">
                Start building →
              </Link>
            </div>
          </nav>

          {/* HERO */}
          <div className="relative z-10 grid md:grid-cols-[1fr,1.15fr] gap-12 items-center">
            <div>
              <span className="inline-flex items-center gap-2 text-[11.5px] font-bold tracking-widest text-white bg-brand-gradient px-4 py-2 rounded-full mb-7 shadow-[0_8px_24px_-6px_rgba(94,143,255,0.5)]">
                <span className="w-1.5 h-1.5 rounded-full bg-white animate-pulse" />
                OUR SERVICE
              </span>
              <h1 className="text-[40px] md:text-[58px] font-black uppercase leading-[1.0] tracking-tight">
                Workflow
                <br />
                <span className="bg-brand-gradient bg-clip-text text-transparent">Automation</span>
              </h1>
              <p className="text-lg font-bold mt-6 mb-3">Automate. Optimize. Accelerate.</p>
              <p className="text-sm text-text-2 leading-relaxed max-w-[400px]">
                FlowMind AI designs intelligent automation workflows that streamline operations, reduce manual work, and drive business efficiency — powered by AI at every step.
              </p>
              <div className="flex gap-3 mt-7">
                <Link href="/register" className="btn-primary">
                  Start Automating →
                </Link>
                <Link href="/contact" className="btn-ghost">
                  Talk to us
                </Link>
              </div>
            </div>

            {/* HUB DIAGRAM */}
            <div className="relative grid grid-cols-[1fr,180px,1fr] items-center gap-0 min-h-[340px]">
              <div className="flex flex-col gap-3.5 relative z-10">
                {inputs.map((item) => (
                  <div key={item.label} className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold">
                    <span className="w-9 h-9 rounded-lg bg-brand-blue/15 text-brand-blue flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>

              <div className="relative flex items-center justify-center">
                <div className="absolute w-[220px] h-[220px] rounded-full bg-brand-blue/30 blur-2xl" />
                <div className="relative w-[168px] h-[168px] rounded-full flex flex-col items-center justify-center gap-2 bg-gradient-to-b from-[#12151F] to-[#0A0C13] shadow-[0_20px_50px_-12px_rgba(94,143,255,0.4)]">
                  <span className="text-4xl">⚙️</span>
                  <span className="text-[11px] font-extrabold tracking-wide text-center uppercase leading-tight">
                    Workflow
                    <br />
                    Automation
                  </span>
                </div>
              </div>

              <div className="flex flex-col gap-3.5 relative z-10">
                {outputs.map((item) => (
                  <div key={item.label} className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold">
                    <span className="w-9 h-9 rounded-lg bg-success/15 text-success flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>
            </div>
          </div>

          {/* BENEFITS */}
          <div className="relative z-10 mt-10 bg-panel border border-border rounded-2xl p-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">BENEFITS FOR YOUR BUSINESS</p>
            <div className="grid grid-cols-2 md:grid-cols-5 gap-5">
              {benefits.map((b) => (
                <div key={b.title} className="flex items-start gap-3">
                  <div className="w-11 h-11 rounded-full bg-gradient-to-br from-brand-blue/15 to-brand-purple/10 border border-border-strong flex items-center justify-center text-lg text-brand-purple flex-shrink-0">
                    {b.icon}
                  </div>
                  <div>
                    <h4 className="text-sm font-extrabold mb-1">{b.title}</h4>
                    <p className="text-[11.5px] text-text-2 leading-relaxed">{b.body}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>

          {/* PROCESS */}
          <div className="relative z-10 mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">OUR WORKFLOW AUTOMATION PROCESS</p>
            <div className="grid grid-cols-2 md:grid-cols-5 gap-4">
              {process.map((p) => (
                <div key={p.num} className="bg-panel border border-border rounded-2xl p-5">
                  <span className="inline-flex items-center justify-center w-6 h-6 rounded-full bg-brand-gradient text-white text-[10.5px] font-extrabold mb-3.5 shadow-[0_6px_16px_-4px_rgba(94,143,255,0.5)]">
                    {p.num}
                  </span>
                  <div className="text-xl mb-3">{p.icon}</div>
                  <h4 className="text-sm font-extrabold tracking-wide mb-1.5">{p.title}</h4>
                  <p className="text-[11.5px] text-text-2 leading-relaxed">{p.body}</p>
                </div>
              ))}
            </div>
          </div>

          {/* CTA FOOTER */}
          <div className="relative z-10 mt-8 bg-gradient-to-br from-brand-blue/10 to-brand-purple/6 border border-border-strong rounded-2xl p-7 flex flex-wrap items-center justify-between gap-6">
            <div className="flex items-center gap-4">
              <div className="w-13 h-13 w-[52px] h-[52px] rounded-2xl bg-brand-gradient flex items-center justify-center text-2xl flex-shrink-0 shadow-[0_12px_30px_-8px_rgba(94,143,255,0.55)]">
                🚀
              </div>
              <div>
                <h3 className="text-base font-extrabold tracking-wide">AUTOMATE TODAY. GROW TOMORROW.</h3>
                <p className="text-xs text-text-2 mt-1 max-w-[380px]">Let FlowMind AI help you build intelligent workflows that drive efficiency and unlock your business potential.</p>
              </div>
            </div>
            <div className="flex gap-7 flex-wrap">
              {['🎯 Custom Solutions', '🔒 Secure & Reliable', '🔗 Integrated & Flexible', '🎧 Ongoing Support'].map((badge) => {
                const [icon, ...rest] = badge.split(' ');
                return (
                  <div key={badge} className="flex flex-col items-center gap-2 text-[10.5px] font-bold text-text-2 text-center">
                    <span className="text-xl text-brand-purple">{icon}</span>
                    {rest.join(' ')}
                  </div>
                );
              })}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
