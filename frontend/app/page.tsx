import Link from 'next/link';

const REPO_URL = 'https://github.com/Abdul2517/flowmind-ai';

const steps = [
  { title: 'Submit a lead', body: 'Enter the company, its message and a description of your ideal customer.' },
  { title: 'AI scores it', body: 'An LLM returns a score, the reason, a next step and a reply draft. The backend checks the format before using it.' },
  { title: 'Rules decide', body: 'Leads that score 70 or more are saved as qualified. Other runs stop there.' },
  { title: 'Every step is logged', body: 'See what each step returned, how long it took and where any error happened.' },
];

const features = [
  { title: 'Checked AI output', body: 'Missing fields, wrong types and out-of-range scores stop the run before anything is saved as qualified.' },
  { title: 'Separate workspaces', body: 'Workflows and run history are limited to each workspace, with role-based access.' },
  { title: 'Flexible execution', body: 'Runs can use Celery and Redis, or run directly in the API on hosts without a worker.' },
  { title: 'Usage limits', body: 'Daily limits for each workspace and the whole service help control AI costs.' },
];

const stack = ['Python', 'FastAPI', 'PostgreSQL', 'SQLAlchemy', 'Celery', 'Redis', 'Next.js', 'TypeScript'];

export default function HomePage() {
  return (
    <div className="min-h-screen px-5 py-6 md:px-10 md:py-8">
      <div className="max-w-[1080px] mx-auto">
        <nav className="flex items-center justify-between gap-4 mb-14 md:mb-20">
          <div className="flex items-center gap-2 font-bold">
            <span className="w-6 h-6 rounded-md bg-brand-gradient" />
            FlowMind AI
          </div>
          <div className="flex items-center gap-4">
            <Link href="/login" className="text-sm font-semibold text-text-2 hover:text-text-1">Log in</Link>
            <Link href="/register" className="btn-primary">Try the demo</Link>
          </div>
        </nav>

        <header className="max-w-[720px] mb-14">
          <p className="text-sm font-semibold text-brand-blue mb-4">Portfolio project</p>
          <h1 className="text-[36px] md:text-[54px] font-extrabold leading-[1.08] tracking-tight mb-5">
            AI lead qualification you can check at every step
          </h1>
          <p className="text-base md:text-lg text-text-2 leading-relaxed mb-7">
            FlowMind scores sales enquiries with AI, applies a clear rule, saves qualified leads and logs each step.
          </p>
          <div className="flex flex-wrap gap-3">
            <Link href="/register" className="btn-primary">Try the demo</Link>
            <a href={REPO_URL} target="_blank" rel="noopener noreferrer" className="btn-ghost">View the code</a>
          </div>
          <p className="text-xs text-text-2 mt-4">Use made-up details. Don&apos;t enter real customer or confidential data.</p>
        </header>

        <section className="mb-14">
          <h2 className="text-xl font-bold mb-5">How it works</h2>
          <ol className="grid sm:grid-cols-2 lg:grid-cols-4 gap-4">
            {steps.map((step, index) => (
              <li key={step.title} className="glass-card p-5">
                <span className="text-sm font-bold text-brand-blue">{index + 1}</span>
                <h3 className="text-sm font-bold mt-2 mb-2">{step.title}</h3>
                <p className="text-sm text-text-2 leading-relaxed">{step.body}</p>
              </li>
            ))}
          </ol>
        </section>

        <section className="mb-14">
          <h2 className="text-xl font-bold mb-5">What&apos;s behind it</h2>
          <div className="grid sm:grid-cols-2 gap-x-10 gap-y-6">
            {features.map((feature) => (
              <div key={feature.title}>
                <h3 className="text-sm font-bold mb-1.5">{feature.title}</h3>
                <p className="text-sm text-text-2 leading-relaxed">{feature.body}</p>
              </div>
            ))}
          </div>
          <p className="text-sm text-text-2 mt-8">Built with {stack.join(', ')}.</p>
        </section>

        <footer className="border-t border-border pt-6 text-sm text-text-2">
          <p>AI scores can be wrong. A person should review every result and reply before using it.</p>
          <p className="mt-2">Built by Abdul Wahab.</p>
        </footer>
      </div>
    </div>
  );
}
