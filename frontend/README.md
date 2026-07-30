# FlowMind AI — Frontend

Real, working Next.js 14 (App Router, TypeScript, Tailwind) frontend for the FlowMind AI workflow automation platform. Talks to the FastAPI backend via a typed API client (`lib/api.ts`) — no mock data anywhere.

## Local development

```bash
npm install
cp .env.local.example .env.local
npm run dev
```

Open http://localhost:3000. Make sure the FastAPI backend (and its Celery worker, for running workflows) is running per the backend README — `.env.local`'s `NEXT_PUBLIC_API_URL` should point at it.

## Deploying to Vercel

1. Push this repo to GitHub (see root project README for the full monorepo push).
2. Go to [vercel.com/new](https://vercel.com/new), import the repo.
3. **Root Directory**: set to `frontend` if this lives inside the monorepo alongside `backend/`.
4. **Environment Variables**: add `NEXT_PUBLIC_API_URL` pointing at your **publicly hosted** backend URL (not `127.0.0.1` — Vercel's servers can't reach your local machine). See the note below.
5. Deploy.

### Important: the backend needs to be publicly hosted too

Vercel only hosts this frontend. For the deployed site to actually log in, list workflows, etc., the FastAPI backend needs a public URL — options include:

- **Render** (free tier, easiest for FastAPI + Postgres + Redis + a background worker for Celery)
- **Railway** (similar, usage-based free tier)
- **Fly.io** (more manual, more control)

Once the backend has a public URL, update `NEXT_PUBLIC_API_URL` in Vercel's Project Settings → Environment Variables to point at it, and update the backend's `BACKEND_CORS_ORIGINS` to include your Vercel domain (e.g. `https://flowmind-ai.vercel.app`).

Until then, this deployment will **look** live but auth/API calls will fail — worth knowing before sharing the link with anyone.

## Project structure

```
app/            — Next.js App Router pages (one folder per route)
components/     — Shared UI (AppShell, Modal, Toast, StatusPill)
lib/api.ts      — Single typed API client — every page calls this, never fetch() directly
lib/auth-context.tsx — Shared login state via React Context
lib/types.ts    — TypeScript types mirroring the backend's Pydantic schemas
```
