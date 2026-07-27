"""
Celery application configuration.

Broker and result backend both point at Redis (already provisioned in
docker-compose.dev.yml) â€” one piece of infrastructure serving two roles is
the right trade-off at this stage; a dedicated RabbitMQ broker is the kind
of thing to introduce when Redis-as-broker actually becomes a throughput
bottleneck, not before.

task_acks_late + worker_prefetch_multiplier=1: a worker acknowledges a task
only after it finishes, and only pulls one task at a time. This means a
worker that crashes mid-execution doesn't lose the task â€” Celery redelivers
it â€” at the cost of slightly lower throughput per worker. For workflow
execution specifically (a task that writes ExecutionLog rows and can have
real side effects like sending Slack messages), "don't silently drop a
partially-run workflow" is worth more than raw throughput.
"""

from celery import Celery

from app.core.config import get_settings

settings = get_settings()

celery_app = Celery(
    "flowmind",
    broker=settings.REDIS_URI,
    backend=settings.REDIS_URI,
    include=["app.workers.tasks"],
)

celery_app.conf.update(
    task_serializer="json",
    accept_content=["json"],
    result_serializer="json",
    timezone="UTC",
    enable_utc=True,
    task_acks_late=True,
    worker_prefetch_multiplier=1,
    task_track_started=True,
)

