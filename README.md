# FlowMind AI

FlowMind AI is a workflow automation app that qualifies sales leads with AI. It scores each enquiry, checks the result against a fixed rule, saves qualified leads and logs every step.

This is a portfolio project, so use made-up data. AI scores can be wrong, and a person should review every result and reply.

## How it works

1. A user enters a company, its message and a description of the ideal customer.
2. An LLM returns a score, summary, reason, next step and reply draft as JSON.
3. The backend checks the result. Missing fields, wrong types or a score outside 0 to 100 stop the run.
4. Leads that score 70 or more are saved as qualified. Other runs stop there.
5. The run history shows each step's status and time, along with the AI's result.

FlowMind never sends the reply draft.

```mermaid
flowchart LR
  UI[Next.js site] --> API[FastAPI]
  API --> DB[(PostgreSQL)]
  API -->|celery mode| Redis[(Redis)] --> Worker[Celery worker]
  API -->|inline mode| Engine[Workflow engine]
  Worker --> Engine
  Engine --> LLM[Groq, OpenAI or Claude]
  Engine --> DB
```

## Main design choices

- **AI output is checked:** it has to match the required fields before the rule uses it or it's saved as a qualified lead.
- **Prompt injection is limited:** lead text is sent as data, separate from the instructions, and the model has no tools. Someone could still write a message that affects the score, so a person needs to review it.
- **Runs are saved before they're queued:** a worker can't look for a run that isn't in the database yet.
- **Repeat deliveries don't run twice:** only one worker can claim a pending run.
- **Daily limits hold under load:** a PostgreSQL lock stops simultaneous requests from getting past the limits.
- **Workspaces are separate:** workflow and run requests are limited to the user's workspace. The contact form is off by default. If it's turned on, only listed platform admins can read its messages.
- **Outgoing requests are restricted:** HTTP request steps are off by default, and Slack steps can only send to Slack's webhook address.

## Tech stack

Python, FastAPI, SQLAlchemy, PostgreSQL, Alembic, Celery, Redis, Next.js, TypeScript and Tailwind CSS

## Run it locally

You need Python 3.12, Node.js 20 or newer, and Docker. These commands are for PowerShell. Start each block from the project folder.

**1. Add your settings.** Copy `backend/.env.example` to `backend/.env`. Set `SECRET_KEY`, `POSTGRES_PASSWORD` and the API key for your AI provider.

**2. Start PostgreSQL and Redis**

```powershell
docker compose --env-file backend/.env -f docker/docker-compose.dev.yml up -d
```

**3. Install the backend and set up the database**

```powershell
python -m venv backend/venv
backend/venv/Scripts/python -m pip install -r backend/requirements-dev.txt
Copy-Item backend/.env .env
$env:PYTHONPATH = "backend"
backend/venv/Scripts/python -m alembic -c database/alembic.ini upgrade head
Remove-Item .env
cd backend
venv/Scripts/python -m scripts.seed_templates
```

Alembic runs from the project folder, so it needs a temporary copy of `.env` there.

**4. Start the API**

```powershell
cd backend
venv/Scripts/python -m uvicorn app.main:app --reload
```

**5. Start the worker in another terminal.** Skip this step if you set `EXECUTION_MODE=inline`.

```powershell
cd backend
venv/Scripts/python -m celery -A app.workers.celery_app worker --pool=solo --loglevel=info
```

`--pool=solo` is needed on Windows.

**6. Start the site in another terminal**

```powershell
cd frontend
npm ci
Copy-Item .env.local.example .env.local
npm run dev
```

Open http://localhost:3000. The API docs are at http://localhost:8000/api/v1/docs.

## Tests

The tests use a real PostgreSQL database, and only the AI response is simulated. **They delete data**, so they only run if the database name ends in `_test`.

```powershell
docker run -d --rm --name flowmind-test-pg -e POSTGRES_USER=test -e POSTGRES_PASSWORD=testpassword -e POSTGRES_DB=flowmind_test -p 127.0.0.1:55432:5432 postgres:16-alpine
$env:TEST_DATABASE_URL = "postgresql://test:testpassword@127.0.0.1:55432/flowmind_test"
cd backend
venv/Scripts/python -m pytest
docker stop flowmind-test-pg
```

They cover AI output checks, workspace separation, admin access, daily limits, queue failures, repeat deliveries, login tokens and restricted outgoing requests.

## Deployment

### Vercel and Neon

Create two Vercel projects from this repository: one with `frontend` as its root directory, and one with `backend`. The API runs in inline mode, so this setup doesn't use Celery or Redis.

Add these settings to the **backend** project:

| Setting | Value |
|---|---|
| `ENVIRONMENT` | `production` |
| `DEBUG` | `false` |
| `SECRET_KEY` | A new random value |
| `DATABASE_URL` | Neon's **direct** connection string, without `-pooler` in the hostname |
| `DATABASE_USE_NULL_POOL` | `true` |
| `EXECUTION_MODE` | `inline` |
| `BACKEND_CORS_ORIGINS` | The site's exact address |
| `CLIENT_IP_HEADER` | `x-forwarded-for`. Vercel replaces this header to stop visitors faking their IP address |
| `GROQ_API_KEY` | Your Groq key |

`backend/vercel.json` gives each request up to 120 seconds. That leaves time for one AI call to time out and be retried.

### Docker

The `Dockerfile` builds the backend. In Celery mode, use the same image for the API and worker, with this worker start command:

```text
celery -A app.workers.celery_app worker --loglevel=info
```

### Every release

Run these commands once, before the new version starts. Set `DATABASE_URL`, `SECRET_KEY` and `PYTHONPATH` first. If you aren't using Docker, run the first command from the project folder with `PYTHONPATH=backend`, and the second from `backend`:

```text
alembic -c database/alembic.ini upgrade head
python -m scripts.seed_templates
```

Before making it public:

- Set a new `SECRET_KEY`, `ENVIRONMENT=production` and `DEBUG=false`.
- Set `BACKEND_CORS_ORIGINS` to the site's exact address.
- In Vercel, set the root directory to `frontend` and `NEXT_PUBLIC_API_URL` to `https://your-backend/api/v1`, then redeploy. The production build stops if this address is missing or isn't HTTPS.
- If your host uses a proxy, set `CLIENT_IP_HEADER`. Otherwise, all visitors can share one sign-in limit. Only use a header your host always replaces, because visitors could fake any other header to avoid the limit.
- Set a spending limit with your AI provider, as well as FlowMind's daily limits.

## Current limits

- Only the Lead Qualification template is active. RAG lookup, Google Sheets and workflow email steps aren't built. The Invoice, Support and Resume templates are hidden until they work from start to finish.
- Workflows run in order and can stop at a rule, but they can't branch. There's no visual editor.
- If a worker crashes after claiming a run, that run stays marked as running. It isn't retried automatically, so its actions don't happen twice.
- Email addresses aren't verified, and there's no password reset or self-service account deletion.
- Login tokens are kept in browser storage. A production version should use secure, HTTP-only cookies.
- Sign-in limits are stored separately in each API process. Daily run limits are shared through the database.

## Author

Built by [Abdul Wahab](https://github.com/Abdul2517).
