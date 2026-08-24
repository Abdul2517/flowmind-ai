/**
 * Central site configuration.
 *
 * Every component imports personal info and links from here — nothing is
 * hardcoded elsewhere.
 *
 * PROJECTS array: every entry here is a real, verified repository from
 * https://github.com/Abdul2517 — pulled directly from the GitHub profile,
 * not invented. Descriptions are intentionally short and generic where the
 * repo's own README wasn't reviewed in detail; the "View Source Code" link
 * is where the real specifics live. Update the description/techStack/
 * liveUrl fields here as each project is documented more fully — never
 * fabricate specifics (tech stack, "impact" numbers) that can't be backed
 * up in a client conversation.
 */

export const siteConfig = {
  name: 'Abdul Wahab',
  title: 'AI Automation Engineer',
  email: 'wahab23076@gmail.com',
  emailHref: 'mailto:wahab23076@gmail.com',
  github: 'https://github.com/Abdul2517',
  githubUsername: 'Abdul2517',
  linkedin: 'https://www.linkedin.com/in/abdulwahab-ml/',
  upwork: 'https://www.upwork.com/freelancers/abdulw150',
};

export type ProjectStatus = 'production' | 'in_development' | 'open_source';

export const STATUS_LABELS: Record<ProjectStatus, string> = {
  production: 'Production Ready',
  in_development: 'In Development',
  open_source: 'Open Source',
};

export interface Project {
  name: string;
  category: string;
  status: ProjectStatus;
  description: string;
  techStack: string[];
  keyFeatures: string[];
  githubUrl: string | null;
  liveUrl: string | null;
}

export const projects: Project[] = [
  {
    name: 'AI Automation Platform',
    category: 'Full-Stack AI SaaS',
    status: 'production',
    description:
      'A multi-tenant workflow automation platform with a real Celery-based execution engine, role-based access control, and a full audit trail for every AI-driven run — the actual system this site is built on top of.',
    techStack: ['FastAPI', 'PostgreSQL', 'Celery', 'Redis', 'Next.js', 'TypeScript'],
    keyFeatures: [
      'Multi-tenant organizations with role-based access control',
      'Real workflow execution engine with per-node audit logs',
      'Team invites, self-serve registration, and a working contact system',
    ],
    githubUrl: 'https://github.com/Abdul2517/flowmind-ai',
    liveUrl: 'https://flowmind-ai-seven.vercel.app',
  },
  {
    name: 'CodeSense',
    category: 'AI Developer Tooling',
    status: 'open_source',
    description:
      'An AI-powered GitHub App that reviews pull requests and learns from merged code over time.',
    techStack: ['Python', 'FastAPI', 'Groq / LLaMA', 'ChromaDB', 'React'],
    keyFeatures: [
      'Automated PR review with confidence-scored feedback',
      'Learns from previously merged pull requests',
      'Dashboard for reviewing agent activity',
    ],
    githubUrl: 'https://github.com/Abdul2517/codesense',
    liveUrl: null,
  },
  {
    name: 'DocuMind',
    category: 'Document AI',
    status: 'in_development',
    description: 'A document intelligence project for extracting and querying information from uploaded files.',
    techStack: ['Python'],
    keyFeatures: ['Document upload and processing pipeline'],
    githubUrl: 'https://github.com/Abdul2517/documind',
    liveUrl: null,
  },
  {
    name: 'Deep Learning Projects',
    category: 'Machine Learning',
    status: 'open_source',
    description: 'A collection of deep learning experiments and coursework projects.',
    techStack: ['Python', 'TensorFlow / PyTorch'],
    keyFeatures: ['Model training and evaluation notebooks'],
    githubUrl: 'https://github.com/Abdul2517/deeplearning.project',
    liveUrl: null,
  },
  {
    name: 'AQI Predictor',
    category: 'Machine Learning',
    status: 'open_source',
    description: 'A machine learning model for predicting air quality index from environmental data.',
    techStack: ['Python', 'scikit-learn'],
    keyFeatures: ['Data preprocessing and feature engineering', 'Trained prediction model'],
    githubUrl: 'https://github.com/Abdul2517/aqi-predictor',
    liveUrl: null,
  },
];

export const testimonials: { quote: string; source: string }[] = [
  // Intentionally empty — no fabricated quotes. Populate only with real,
  // permission-cleared client feedback.
];
