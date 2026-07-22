# FlowMind AI — Database Design (Phase 2)

## Entity-Relationship Diagram

```mermaid
erDiagram
    ORGANIZATIONS ||--o{ USERS : has
    ORGANIZATIONS ||--o{ WORKFLOWS : owns
    ORGANIZATIONS ||--o{ WORKFLOW_EXECUTIONS : owns
    ORGANIZATIONS ||--o{ API_KEYS : owns
    ORGANIZATIONS ||--o{ AI_CONVERSATIONS : owns

    USERS ||--o{ WORKFLOWS : creates
    USERS ||--o{ NOTIFICATIONS : receives
    USERS ||--o{ API_KEYS : creates

    TEMPLATES ||--o{ WORKFLOWS : "cloned into"

    WORKFLOWS ||--o{ WORKFLOW_NODES : contains
    WORKFLOWS ||--o{ WORKFLOW_EXECUTIONS : "runs as"

    WORKFLOW_NODES ||--o{ EXECUTION_LOGS : "logged by"
    WORKFLOW_EXECUTIONS ||--o{ EXECUTION_LOGS : contains
    WORKFLOW_EXECUTIONS ||--o{ AI_CONVERSATIONS : "may produce"

    CONTACT_INQUIRIES {
        uuid id PK
        string name
        string email
        string subject
        text message
        enum status
        bool honeypot_triggered
    }

    ORGANIZATIONS {
        uuid id PK
        string name
        string slug UK
        string plan
        bool is_active
    }

    USERS {
        uuid id PK
        uuid organization_id FK
        string email UK
        string hashed_password
        enum role
        bool is_active
        string google_id UK
    }

    TEMPLATES {
        uuid id PK
        string slug UK
        string name
        enum category
        jsonb default_nodes
    }

    WORKFLOWS {
        uuid id PK
        uuid organization_id FK
        uuid created_by_id FK
        uuid template_id FK
        string name
        enum status
        bool is_deleted
    }

    WORKFLOW_NODES {
        uuid id PK
        uuid workflow_id FK
        enum node_type
        int order_index
        jsonb config
    }

    WORKFLOW_EXECUTIONS {
        uuid id PK
        uuid workflow_id FK
        uuid organization_id FK
        enum status
        enum triggered_by
        string task_id
        int duration_ms
    }

    EXECUTION_LOGS {
        uuid id PK
        uuid execution_id FK
        uuid node_id FK
        enum status
        jsonb input_data
        jsonb output_data
        int ai_tokens_used
        float ai_cost_usd
    }

    API_KEYS {
        uuid id PK
        uuid organization_id FK
        string key_prefix
        string hashed_key
        enum scope
        bool is_revoked
    }

    AI_CONVERSATIONS {
        uuid id PK
        uuid organization_id FK
        uuid workflow_execution_id FK
        string channel
        jsonb messages
        bool was_escalated
    }

    NOTIFICATIONS {
        uuid id PK
        uuid user_id FK
        enum type
        string title
        bool is_read
    }
```

## Design principles applied

1. **Row-level multi-tenancy.** Every tenant-scoped table carries `organization_id`. `BaseRepository` (Phase 2) makes it structurally impossible to query without that filter — see `repositories/base.py` docstring for the full rationale and the alternatives considered.

2. **Workflow-as-data.** `workflows` + `workflow_nodes` model a DAG generically via a `node_type` enum + JSONB `config`, rather than one hardcoded pipeline per template. Adding "Lead Generation Automation" later means inserting a new `Template` row and teaching the execution engine (Phase 5) one new `NodeType` — not altering this schema.

3. **Execution split into header + log lines.** `workflow_executions` (one row per run, cheap to list) is separate from `execution_logs` (many rows per run, the full audit trail). This keeps the dashboard's hot-path query light while still supporting full compliance-grade tracing.

4. **UUID primary keys everywhere**, chosen over auto-increment integers to avoid leaking row-count/business-volume through the API and to keep IDs safely generatable outside a single writer (relevant once Celery workers or future read replicas enter the picture).

5. **`contact_inquiries` is intentionally the one global (non-tenant) table** — public visitors submitting the contact form have no organization yet.

## Common mistakes this schema avoids

- **Forgetting soft-delete on a table users can "delete" from the UI.** `Workflow.is_deleted` exists because hard-deleting a workflow would cascade-delete its entire execution history — which is exactly the audit trail an enterprise customer needs to keep even after a workflow is retired.
- **Storing AI provider secrets in plaintext.** `ApiKey.hashed_key` follows the Stripe/GitHub pattern: hash at rest, show the full key exactly once at creation.
- **One giant `executions` table with everything in it.** Splitting header/log avoids a table that's simultaneously the dashboard's most-queried table and its heaviest one.
