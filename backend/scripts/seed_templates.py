"""
Seed script â€” inserts the template catalog.

Only templates that work from start to finish are active. The others stay in the
catalog with is_active=False until their missing steps are built.

Run manually (idempotent â€” safe to re-run, upserts by slug):
    python -m scripts.seed_templates

This is deliberately a standalone script, not a migration. Migrations
should only ever change schema; seeding reference/catalog data through
Alembic is a common anti-pattern because it couples data lifecycle to
schema lifecycle (rolling back a migration would delete seed data that
has nothing to do with the schema change being reverted).
"""

import asyncio

from sqlalchemy import select

from app.core.database import AsyncSessionLocal
from app.models.platform import Template, TemplateCategory

TEMPLATES = [
    {
        "slug": "lead-qualification",
        "name": "Lead Qualification",
        "description": (
            "Scores a sales enquiry against your ideal customer, explains the score, suggests a next "
            "step and drafts a reply. Leads that score 70 or more are saved as qualified."
        ),
        "category": TemplateCategory.SALES_CRM,
        "icon": "target",
        "is_active": True,
        "default_nodes": [
            {
                "node_type": "trigger_manual",
                "label": "Lead submitted",
                "order_index": 0,
                "position_x": 40, "position_y": 70,
                "config": {},
            },
            {
                "node_type": "ai_prompt",
                "label": "Qualify lead with AI",
                "order_index": 1,
                "position_x": 320, "position_y": 70,
                "config": {
                    "input_keys": ["company", "message", "ideal_customer"],
                    "system_prompt": (
                        "You help a sales team qualify enquiries. Compare the enquiry in 'message' with the "
                        "'ideal_customer' description. Use only the information provided, and don't invent "
                        "details such as budgets, names or company size. If important details are missing, "
                        "lower the score and ask for them in the next step. If the enquiry clearly isn't a fit, "
                        "say so in the next step, politely decline in the reply draft, and don't try to sell "
                        "them something else. Write the reply draft in the same language as 'message', and "
                        "the other text fields in English. In the reply draft, don't make promises, state "
                        "prices or use placeholders such as [Your Name]."
                    ),
                    "output_fields": {
                        "score": {"type": "integer", "min": 0, "max": 100, "description": "how well the lead fits"},
                        "summary": {"type": "string", "description": "what the lead needs, in one sentence"},
                        "reason": {"type": "string", "description": "why the lead got this score"},
                        "next_step": {"type": "string", "description": "what the sales team should do next"},
                        "reply_draft": {"type": "string", "description": "a short, polite reply for a person to review"},
                    },
                },
            },
            {
                "node_type": "condition",
                "label": "Score is 70 or more",
                "order_index": 2,
                "position_x": 600, "position_y": 70,
                "config": {"expression": "score >= 70"},
            },
            {
                "node_type": "database_write",
                "label": "Save qualified lead",
                "order_index": 3,
                "position_x": 880, "position_y": 70,
                "config": {"table": "qualified_leads"},
            },
        ],
    },
    {
        "slug": "invoice-processing",
        "name": "Invoice Processing",
        "description": (
            "OCR extracts vendor, line items, and totals from any invoice format, "
            "validates against a confidence threshold, and writes straight to your ledger."
        ),
        "category": TemplateCategory.DOCUMENT_AI,
        "icon": "file-text",
        "is_active": False,  # needs a document input and OCR for scanned files
        "default_nodes": [
            {
                "node_type": "trigger_email",
                "label": "Email received",
                "order_index": 0,
                "position_x": 40, "position_y": 70,
                "config": {"trigger_address": "inbound@vendor"},
            },
            {
                "node_type": "ai_document_ocr",
                "label": "Document AI / OCR",
                "order_index": 1,
                "position_x": 360, "position_y": 70,
                "config": {
                    "ai_provider": "openai",
                    "extraction_fields": ["vendor_name", "invoice_total", "due_date", "line_items"],
                    "confidence_threshold": 0.90,
                },
            },
            {
                "node_type": "condition",
                "label": "Confidence check",
                "order_index": 2,
                "position_x": 680, "position_y": 70,
                "config": {"expression": "confidence >= 0.90"},
            },
            {
                "node_type": "database_write",
                "label": "Insert into invoices table",
                "order_index": 3,
                "position_x": 840, "position_y": 230,
                "config": {"table": "invoices"},
            },
        ],
    },
    {
        "slug": "customer-support-agent",
        "name": "Customer Support Agent",
        "description": (
            "Answers from your knowledge base across email, chat, and Slack â€” "
            "escalates to a human whenever confidence drops below threshold."
        ),
        "category": TemplateCategory.CUSTOMER_SUPPORT,
        "icon": "message-circle",
        "is_active": False,  # needs RAG lookup and email sending
        "default_nodes": [
            {
                "node_type": "trigger_webhook",
                "label": "Support request received",
                "order_index": 0,
                "position_x": 40, "position_y": 70,
                "config": {"channels": ["email", "chat", "slack"]},
            },
            {
                "node_type": "ai_rag_lookup",
                "label": "Knowledge base lookup",
                "order_index": 1,
                "position_x": 320, "position_y": 70,
                "config": {"knowledge_base_id": None, "top_k": 5},
            },
            {
                "node_type": "condition",
                "label": "Confidence check",
                "order_index": 2,
                "position_x": 600, "position_y": 70,
                "config": {"expression": "confidence >= 0.80"},
            },
            {
                "node_type": "ai_prompt",
                "label": "Draft reply",
                "order_index": 3,
                "position_x": 880, "position_y": 20,
                "config": {"ai_provider": "anthropic", "system_prompt": "Answer using only the retrieved context."},
            },
            {
                "node_type": "email_send",
                "label": "Send reply",
                "order_index": 4,
                "position_x": 1140, "position_y": 20,
                "config": {},
            },
            {
                "node_type": "slack_message",
                "label": "Escalate to human",
                "order_index": 5,
                "position_x": 880, "position_y": 180,
                "config": {"channel": "#support-escalations"},
            },
        ],
    },
    {
        "slug": "resume-screening",
        "name": "Resume Screening & ATS",
        "description": (
            "Parses resumes against your job criteria, scores and ranks every candidate, "
            "and routes top matches directly to your hiring pipeline."
        ),
        "category": TemplateCategory.HR_RECRUITING,
        "icon": "clipboard-list",
        "is_active": False,  # needs a resume input and a scoring step
        "default_nodes": [
            {
                "node_type": "trigger_webhook",
                "label": "Application submitted",
                "order_index": 0,
                "position_x": 40, "position_y": 70,
                "config": {},
            },
            {
                "node_type": "ai_document_ocr",
                "label": "Parse resume",
                "order_index": 1,
                "position_x": 320, "position_y": 70,
                "config": {"extraction_fields": ["name", "email", "skills", "experience_years", "education"]},
            },
            {
                "node_type": "ai_prompt",
                "label": "Score against criteria",
                "order_index": 2,
                "position_x": 600, "position_y": 70,
                "config": {"ai_provider": "openai", "scoring_criteria": []},
            },
            {
                "node_type": "condition",
                "label": "Score threshold",
                "order_index": 3,
                "position_x": 880, "position_y": 70,
                "config": {"expression": "score >= 70"},
            },
            {
                "node_type": "database_write",
                "label": "Add to candidate pipeline",
                "order_index": 4,
                "position_x": 1140, "position_y": 70,
                "config": {"table": "candidates"},
            },
        ],
    },
]


async def seed_templates() -> None:
    async with AsyncSessionLocal() as session:
        for tpl_data in TEMPLATES:
            existing = await session.execute(select(Template).where(Template.slug == tpl_data["slug"]))
            existing_row = existing.scalar_one_or_none()
            if existing_row is not None:
                for key, value in tpl_data.items():
                    setattr(existing_row, key, value)
                print(f"Updated template: {tpl_data['slug']}")
            else:
                session.add(Template(**tpl_data))
                print(f"Created template: {tpl_data['slug']}")
        await session.commit()


if __name__ == "__main__":
    asyncio.run(seed_templates())

