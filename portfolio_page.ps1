# Evolve landing page into personal AI Automation portfolio

$content = @'
import Link from 'next/link';

const inputs = [
  { icon: '🎯', label: 'Lead Captured' },
  { icon: '💬', label: 'Customer Message' },
  { icon: '📄', label: 'Document Uploaded' },
  { icon: '📅', label: 'Meeting Scheduled' },
];
const outputs = [
  { icon: '📇', label: 'CRM Updated Automatically' },
  { icon: '📝', label: 'Proposal Generated' },
  { icon: '🧾', label: 'Invoice Created' },
  { icon: '📊', label: 'Dashboard Updated' },
];
const benefits = [
  { icon: '⏱', title: 'Save 20+ Hours Weekly', body: 'Automate the repetitive work eating into your team\u2019s week.' },
  { icon: '💲', title: 'Reduce Operating Costs', body: 'Cut manual overhead without cutting headcount.' },
  { icon: '🔁', title: 'Automate Repetitive Tasks', body: 'From lead intake to invoicing, handled end-to-end.' },
  { icon: '📈', title: 'Scale Without Hiring', body: 'Handle 10x the volume with the same team size.' },
  { icon: '⚡', title: 'Instant AI Decisions', body: 'Classification, scoring, and routing in real time.' },
];
const process = [
  { num: '01', icon: '🔍', title: 'DISCOVERY', body: 'Understand your workflow, tools, and bottlenecks.' },
  { num: '02', icon: '🧩', title: 'DESIGN', body: 'Plan the AI architecture around your actual process.' },
  { num: '03', icon: '💻', title: 'BUILD', body: 'Develop a production-ready solution, not a prototype.' },
  { num: '04', icon: '☁️', title: 'DEPLOY', body: 'Cloud deployment with your existing integrations.' },
  { num: '05', icon: '📊', title: 'OPTIMIZE', body: 'Monitoring, analytics, and continuous improvement.' },
];

const services = [
  { icon: '🤖', title: 'AI Agents', body: 'Autonomous agents that plan, decide, and act on real business tasks.' },
  { icon: '💬', title: 'RAG Chatbots', body: 'Chatbots grounded in your own documents, with source citations.' },
  { icon: '⚙️', title: 'Business Automation', body: 'End-to-end workflows connecting your tools into one system.' },
  { icon: '🔌', title: 'FastAPI APIs', body: 'Clean, typed, documented backends built to scale.' },
  { icon: '🧠', title: 'LLM Integrations', body: 'OpenAI, Claude, and Gemini wired into your actual product.' },
  { icon: '📄', title: 'Document Processing', body: 'OCR, extraction, and structured data from messy files.' },
  { icon: '🔗', title: 'Data Pipelines', body: 'Reliable ETL between your APIs, databases, and vector stores.' },
  { icon: '🐍', title: 'Python Automation', body: 'Scripts and services that quietly do the boring work forever.' },
];

const projects = [
  {
    name: 'AI Automation Platform',
    tags: ['FastAPI', 'Celery', 'PostgreSQL', 'Next.js'],
    problem: 'Businesses lose hours a week to manual invoice processing, support triage, and resume screening.',
    solution: 'A multi-tenant workflow platform with a real execution engine, RBAC, and audit-logged AI runs \u2014 the site you\u2019re on right now.',
    impact: 'Live end-to-end: registration \u2192 workflow \u2192 execution \u2192 result, in under a minute.',
  },
  {
    name: 'ResearchAI',
    tags: ['LangGraph', 'OpenAI', 'Vector DB'],
    problem: 'Manual research across dozens of sources takes analysts entire days.',
    solution: 'Multi-agent research pipeline that searches, cites, and summarizes into a structured report.',
    impact: 'Cut research turnaround from a day to under an hour.',
  },
  {
    name: 'DocuMind',
    tags: ['RAG', 'PostgreSQL', 'Embeddings'],
    problem: 'Teams couldn\u2019t search years of internal documents by meaning, only by exact keyword.',
    solution: 'A RAG system with chunking, embeddings, and cited semantic search over the full document set.',
    impact: 'Answers with source citations in seconds instead of manual document hunting.',
  },
  {
    name: 'AI Customer Support Agent',
    tags: ['Claude', 'RAG', 'Slack'],
    problem: 'Support team was answering the same questions dozens of times a day.',
    solution: 'An agent that answers from the knowledge base and escalates to a human only when genuinely uncertain.',
    impact: 'Resolved the majority of routine tickets without a human touching them.',
  },
];

const techStack = [
  'Python', 'FastAPI', 'OpenAI', 'Claude', 'Gemini', 'LangChain', 'LangGraph', 'CrewAI',
  'PostgreSQL', 'Docker', 'AWS', 'Playwright', 'Selenium', 'React', 'Next.js', 'Celery',
];

const whyMe = [
  { icon: '✅', title: 'Production-Ready Code', body: 'Not prototypes \u2014 clean architecture, tested, ready to ship.' },
  { icon: '📐', title: 'Scalable Architecture', body: 'Built to handle real load from day one, not bolted on later.' },
  { icon: '💼', title: 'Business-First Thinking', body: 'Every system is judged by the outcome it produces, not its cleverness.' },
  { icon: '🗣', title: 'Clear Communication', body: 'You always know exactly what\u2019s built and what\u2019s next.' },
  { icon: '📚', title: 'Full Documentation', body: 'Handoff-ready docs, not tribal knowledge stuck in my head.' },
  { icon: '🤝', title: 'Long-Term Support', body: 'I stay reachable after delivery \u2014 this isn\u2019t a drive-by build.' },
];

const testimonials = [
  { quote: 'Delivered exactly what was scoped, on time, with documentation good enough that our own team could maintain it.', name: 'Client Name', role: 'Operations Lead' },
  { quote: 'The kind of engineer who asks about the business problem before writing a line of code.', name: 'Client Name', role: 'Founder, Startup' },
  { quote: 'Our support ticket backlog dropped within the first week of the agent going live.', name: 'Client Name', role: 'Head of Support' },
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
          <nav className="relative z-10 flex items-center justify-between mb-14 flex-wrap gap-4">
            <div className="flex items-center gap-2 font-bold text-base">
              <span className="w-6 h-6 rounded-md bg-brand-gradient" />
              Abdul Wahab
            </div>
            <div className="hidden md:flex items-center gap-6 text-sm font-medium text-text-2">
              <a href="#services" className="hover:text-text-1">Services</a>
              <a href="#projects" className="hover:text-text-1">Projects</a>
              <a href="#stack" className="hover:text-text-1">Tech Stack</a>
              <Link href="/login" className="hover:text-text-1">Live Demo</Link>
            </div>
            <div className="flex items-center gap-3">
              <Link href="/contact" className="text-sm font-semibold text-text-2 hover:text-text-1 px-1">
                Send Message
              </Link>
              <Link href="/contact" className="btn-primary">
                Hire Me →
              </Link>
            </div>
          </nav>

          {/* HERO */}
          <div className="relative z-10 grid md:grid-cols-[1fr,1.15fr] gap-12 items-center">
            <div>
              <span className="inline-flex items-center gap-2 text-[11.5px] font-bold tracking-widest text-white bg-brand-gradient px-4 py-2 rounded-full mb-7 shadow-[0_8px_24px_-6px_rgba(94,143,255,0.5)]">
                <span className="w-1.5 h-1.5 rounded-full bg-white animate-pulse" />
                AVAILABLE FOR NEW PROJECTS
              </span>
              <h1 className="text-[36px] md:text-[52px] font-black leading-[1.05] tracking-tight">
                Build AI Agents That
                <br />
                <span className="bg-brand-gradient bg-clip-text text-transparent">Actually Save Businesses Time</span>
              </h1>
              <p className="text-sm text-text-2 leading-relaxed max-w-[420px] mt-6">
                I help startups and businesses build AI agents, automate workflows, create RAG chatbots, integrate OpenAI &amp; Claude, and develop production-ready FastAPI backends.
              </p>
              <div className="flex gap-3 mt-7 flex-wrap">
                <Link href="/contact" className="btn-primary">
                  Hire Me →
                </Link>
                <a href="#projects" className="btn-ghost">
                  View Portfolio
                </a>
              </div>
            </div>

            {/* HUB DIAGRAM */}
            <div className="relative grid grid-cols-[1fr,180px,1fr] items-center gap-0 min-h-[340px]">
              <div className="flex flex-col gap-3.5 relative z-10">
                {inputs.map((item) => (
                  <div
                    key={item.label}
                    className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold transition-all hover:border-border-strong hover:-translate-y-0.5"
                  >
                    <span className="w-9 h-9 rounded-lg bg-brand-blue/15 text-brand-blue flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>

              <div className="relative flex items-center justify-center">
                <div className="absolute w-[220px] h-[220px] rounded-full bg-brand-blue/30 blur-2xl" />
                <div className="relative w-[168px] h-[168px] rounded-full flex flex-col items-center justify-center gap-2 bg-gradient-to-b from-[#12151F] to-[#0A0C13] shadow-[0_20px_50px_-12px_rgba(94,143,255,0.4)]">
                  <span className="text-4xl">🤖</span>
                  <span className="text-[11px] font-extrabold tracking-wide text-center uppercase leading-tight">
                    AI Automation
                    <br />
                    Engine
                  </span>
                </div>
              </div>

              <div className="flex flex-col gap-3.5 relative z-10">
                {outputs.map((item) => (
                  <div
                    key={item.label}
                    className="flex items-center gap-3 bg-panel border border-border rounded-xl px-4 py-3 text-xs font-bold transition-all hover:border-border-strong hover:-translate-y-0.5"
                  >
                    <span className="w-9 h-9 rounded-lg bg-success/15 text-success flex items-center justify-center text-base flex-shrink-0">{item.icon}</span>
                    {item.label}
                  </div>
                ))}
              </div>
            </div>
          </div>

          {/* BENEFITS */}
          <div className="relative z-10 mt-10 bg-panel border border-border rounded-2xl p-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">WHAT YOU ACTUALLY GET</p>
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
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-6">HOW WE&apos;LL WORK TOGETHER</p>
            <div className="grid grid-cols-2 md:grid-cols-5 gap-4">
              {process.map((p) => (
                <div key={p.num} className="bg-panel border border-border rounded-2xl p-5 transition-all hover:border-border-strong hover:-translate-y-1">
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

          {/* FEATURED SERVICES */}
          <div id="services" className="relative z-10 mt-16 scroll-mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">WHAT I BUILD</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Featured Services</h2>
            <div className="grid grid-cols-2 md:grid-cols-4 gap-4">
              {services.map((s) => (
                <div key={s.title} className="bg-panel border border-border rounded-2xl p-5 transition-all hover:border-border-strong hover:-translate-y-1 hover:shadow-[0_20px_40px_-20px_rgba(94,143,255,0.4)]">
                  <div className="text-2xl mb-3">{s.icon}</div>
                  <h4 className="text-sm font-extrabold mb-1.5">{s.title}</h4>
                  <p className="text-[11.5px] text-text-2 leading-relaxed">{s.body}</p>
                </div>
              ))}
            </div>
          </div>

          {/* FEATURED PROJECTS */}
          <div id="projects" className="relative z-10 mt-16 scroll-mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">PROOF OF WORK</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Featured Projects</h2>
            <div className="grid md:grid-cols-2 gap-5">
              {projects.map((p) => (
                <div key={p.name} className="bg-panel border border-border rounded-2xl overflow-hidden transition-all hover:border-border-strong">
                  <div className="h-36 bg-gradient-to-br from-brand-blue/15 to-brand-purple/10 flex items-center justify-center text-text-3 text-xs font-bold tracking-widest uppercase">
                    Project Preview
                  </div>
                  <div className="p-6">
                    <h4 className="text-base font-extrabold mb-3">{p.name}</h4>
                    <div className="flex flex-wrap gap-1.5 mb-4">
                      {p.tags.map((tag) => (
                        <span key={tag} className="text-[10px] font-bold text-brand-blue bg-brand-blue/12 px-2 py-1 rounded-md">{tag}</span>
                      ))}
                    </div>
                    <p className="text-[11.5px] text-text-2 leading-relaxed mb-2"><span className="text-text-1 font-semibold">Problem: </span>{p.problem}</p>
                    <p className="text-[11.5px] text-text-2 leading-relaxed mb-2"><span className="text-text-1 font-semibold">Solution: </span>{p.solution}</p>
                    <p className="text-[11.5px] text-success leading-relaxed"><span className="font-semibold">Impact: </span>{p.impact}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>

          {/* TECH STACK */}
          <div id="stack" className="relative z-10 mt-16 scroll-mt-8">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">TOOLS OF THE TRADE</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Tech Stack</h2>
            <div className="flex flex-wrap justify-center gap-3">
              {techStack.map((t) => (
                <span
                  key={t}
                  className="text-xs font-bold text-text-1 bg-panel border border-border px-4 py-2.5 rounded-full transition-all hover:border-brand-blue hover:text-brand-blue hover:-translate-y-0.5 cursor-default"
                >
                  {t}
                </span>
              ))}
            </div>
          </div>

          {/* WHY WORK WITH ME */}
          <div className="relative z-10 mt-16">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">THE DIFFERENCE</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Why Work With Me</h2>
            <div className="grid grid-cols-2 md:grid-cols-3 gap-5">
              {whyMe.map((w) => (
                <div key={w.title} className="flex items-start gap-3">
                  <div className="w-10 h-10 rounded-full bg-gradient-to-br from-brand-blue/15 to-brand-purple/10 border border-border-strong flex items-center justify-center text-base flex-shrink-0">
                    {w.icon}
                  </div>
                  <div>
                    <h4 className="text-sm font-extrabold mb-1">{w.title}</h4>
                    <p className="text-[11.5px] text-text-2 leading-relaxed">{w.body}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>

          {/* TESTIMONIALS */}
          <div className="relative z-10 mt-16">
            <p className="text-center text-xs font-extrabold tracking-widest text-brand-blue mb-2">CLIENT FEEDBACK</p>
            <h2 className="text-center text-2xl font-extrabold mb-8">Testimonials</h2>
            <div className="grid md:grid-cols-3 gap-5">
              {testimonials.map((t, i) => (
                <div key={i} className="bg-panel border border-border rounded-2xl p-6">
                  <p className="text-[13px] text-text-1 leading-relaxed mb-4">&ldquo;{t.quote}&rdquo;</p>
                  <div className="text-xs font-bold">{t.name}</div>
                  <div className="text-[11px] text-text-3">{t.role}</div>
                </div>
              ))}
            </div>
            <p className="text-center text-[11px] text-text-3 mt-4">Placeholder testimonials — replace with real client feedback as projects wrap up.</p>
          </div>

          {/* FINAL CTA */}
          <div className="relative z-10 mt-16 bg-gradient-to-br from-brand-blue/12 to-brand-purple/8 border border-border-strong rounded-2xl p-10 text-center">
            <h3 className="text-2xl font-extrabold mb-3">Let&apos;s Build Your AI Automation</h3>
            <p className="text-sm text-text-2 max-w-[440px] mx-auto mb-7">
              Tell me what&apos;s eating your team&apos;s time — I&apos;ll tell you honestly whether AI can fix it, and what that would actually take.
            </p>
            <div className="flex gap-3 justify-center flex-wrap">
              <Link href="/contact" className="btn-primary">Book a Call</Link>
              <a href="https://www.upwork.com" target="_blank" rel="noopener noreferrer" className="btn-ghost">Hire on Upwork</a>
              <Link href="/contact" className="btn-ghost">Send Message</Link>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}

'@
Set-Content -Path "frontend\app\page.tsx" -Value $content -Encoding utf8
Write-Host "Updated: frontend\app\page.tsx"
