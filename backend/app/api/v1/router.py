"""
v1 API router â€” aggregates every endpoint module under one prefix.

Why a dedicated aggregator instead of including each endpoint router
directly in main.py: as Phase 4/5 add workflows, templates, executions,
contact, etc., main.py should not grow a new `app.include_router(...)` line
per feature. This file is the one place that lists "what exists in the API
today" â€” main.py just mounts this one router once.
"""

from fastapi import APIRouter

from app.api.v1.endpoints import auth, contact, executions, organization, templates, workflows
from app.core.config import get_settings

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(organization.router)
api_router.include_router(templates.router)
api_router.include_router(workflows.router)
api_router.include_router(executions.router)
if get_settings().ENABLE_CONTACT_FORM:
    api_router.include_router(contact.router)

