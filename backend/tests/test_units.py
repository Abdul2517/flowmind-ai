"""Tests for logic that doesn't need the API."""

import httpx
import pytest

from app.core.config import _to_asyncpg_url, get_settings
from app.core.exceptions import ConfigurationError, ExternalServiceError
from app.services.execution import executors
from app.services.execution.condition_evaluator import evaluate_condition
from app.services.execution.executors import NodeExecutionContext
from app.services.execution.structured_output import parse_json_object, validate_fields

FIELDS = {"score": {"type": "integer", "min": 0, "max": 100}, "reason": {"type": "string"}}


def node(config, context=None, **settings):
    return NodeExecutionContext(
        config=config, context=context or {}, settings=get_settings().model_copy(update=settings)
    )


def test_hosted_database_url_is_converted_for_asyncpg():
    url = _to_asyncpg_url("postgres://u:p%40ss@db.example.com/app?sslmode=require&channel_binding=require")
    assert url == "postgresql+asyncpg://u:p%40ss@db.example.com/app?ssl=require"


def test_non_postgres_database_url_is_rejected():
    with pytest.raises(ValueError):
        _to_asyncpg_url("mysql://u:p@host/db")


def test_json_in_a_code_block_is_parsed():
    assert parse_json_object('```json\n{"score": 80}\n```') == {"score": 80}


@pytest.mark.parametrize("bad", ["not json", "[1, 2]", ""])
def test_invalid_json_is_rejected(bad):
    with pytest.raises(ExternalServiceError):
        parse_json_object(bad)


@pytest.mark.parametrize(
    "bad",
    [
        {"score": 101, "reason": "x"},
        {"score": -1, "reason": "x"},
        {"score": "90", "reason": "x"},
        {"score": True, "reason": "x"},
        {"score": 90, "reason": "  "},
        {"score": 90},
    ],
)
def test_invalid_ai_fields_are_rejected(bad):
    with pytest.raises(ExternalServiceError):
        validate_fields(bad, FIELDS)


def test_undeclared_ai_fields_are_dropped():
    data = {"score": 90, "reason": "fit", "company": "overwritten"}
    assert validate_fields(data, FIELDS) == {"score": 90, "reason": "fit"}


def test_conditions_compare_values_but_do_not_run_code():
    assert evaluate_condition("score >= 70", {"score": 70}) is True
    for expression in ("__import__('os').getcwd()", "score.real > 1", "missing > 1"):
        with pytest.raises(ValueError):
            evaluate_condition(expression, {"score": 70})
    with pytest.raises(ValueError):
        evaluate_condition("score >= 70", {"score": "high"})


async def test_http_request_nodes_are_off_by_default():
    with pytest.raises(ConfigurationError):
        await executors._http_request(node({"url": "http://169.254.169.254/latest/meta-data"}))


@pytest.mark.parametrize(
    "url",
    [
        "http://hooks.slack.com/services/a",
        "https://hooks.slack.com.evil.test/services/a",
        "https://user@hooks.slack.com/services/a",
        "https://hooks.slack.com:8443/services/a",
        "http://127.0.0.1:6379/services/a",
    ],
)
async def test_slack_messages_only_go_to_slack(url):
    with pytest.raises(ConfigurationError):
        await executors._slack_message(node({"webhook_url": url}))


async def test_a_message_rejected_by_slack_is_a_failure(monkeypatch):
    real_client = httpx.AsyncClient
    transport = httpx.MockTransport(lambda request: httpx.Response(404))
    monkeypatch.setattr(executors.httpx, "AsyncClient", lambda **kw: real_client(transport=transport, **kw))
    with pytest.raises(ExternalServiceError):
        await executors._slack_message(node({"webhook_url": "https://hooks.slack.com/services/a"}))


@pytest.mark.parametrize("provider", ["groq", "openai", "anthropic"])
async def test_missing_ai_key_gives_a_clear_error(provider):
    with pytest.raises(ConfigurationError, match="not configured"):
        await executors._ai_prompt(node({"ai_provider": provider}))


def test_ai_clients_work_with_the_pinned_packages():
    # Some SDK and httpx versions fail as soon as a client is created.
    from anthropic import AsyncAnthropic
    from openai import AsyncOpenAI

    AsyncOpenAI(api_key="test")
    AsyncAnthropic(api_key="test")


@pytest.mark.parametrize("kind", ["wrong key", "unsigned", "expired", "no expiry"])
def test_unsafe_login_tokens_are_rejected(kind):
    from datetime import datetime, timedelta, timezone

    import jwt

    from app.core.security import decode_token

    now = datetime.now(timezone.utc)
    claims = {"sub": "user", "type": "access", "exp": now + timedelta(minutes=5)}
    key, algorithm = get_settings().SECRET_KEY, "HS256"
    if kind == "wrong key":
        key = "a-different-secret-key-that-is-long-enough"
    elif kind == "unsigned":
        key, algorithm = None, "none"
    elif kind == "expired":
        claims["exp"] = now - timedelta(minutes=5)
    else:
        del claims["exp"]
    with pytest.raises(jwt.PyJWTError):
        decode_token(jwt.encode(claims, key, algorithm=algorithm))


def ip_request(*header_values):
    from starlette.requests import Request

    headers = [(b"x-forwarded-for", value.encode()) for value in header_values]
    return Request({"type": "http", "headers": headers, "client": ("10.0.0.1", 1234)})


def test_visitor_ip_headers_are_ignored_by_default():
    from app.core.rate_limit import get_client_ip

    assert get_client_ip(ip_request("203.0.113.5")) == "10.0.0.1"


@pytest.mark.parametrize(
    ("values", "expected"),
    [
        (["203.0.113.5"], "203.0.113.5"),
        (["1.2.3.4, 203.0.113.5"], "10.0.0.1"),  # more than one address
        (["1.2.3.4", "203.0.113.5"], "10.0.0.1"),  # repeated header
        (["not-an-ip"], "10.0.0.1"),
        ([], "10.0.0.1"),
    ],
)
def test_a_trusted_ip_header_must_hold_one_valid_address(monkeypatch, values, expected):
    from app.core import rate_limit

    trusted = get_settings().model_copy(update={"CLIENT_IP_HEADER": "x-forwarded-for"})
    monkeypatch.setattr(rate_limit, "get_settings", lambda: trusted)
    assert rate_limit.get_client_ip(ip_request(*values)) == expected


def test_one_ipv6_network_shares_a_limit(monkeypatch):
    from app.core import rate_limit

    trusted = get_settings().model_copy(update={"CLIENT_IP_HEADER": "x-forwarded-for"})
    monkeypatch.setattr(rate_limit, "get_settings", lambda: trusted)
    keys = [rate_limit.rate_limit_key(ip_request(ip)) for ip in ("2001:db8::1", "2001:db8::2", "2001:db8:0:1::1")]
    assert keys[0] == keys[1] != keys[2]


@pytest.mark.parametrize(("enabled", "expected"), [(None, "False"), ("true", "True")])
def test_contact_form_is_only_available_when_turned_on(enabled, expected):
    # Routes are added when the app is imported, so check each setting in a new process.
    import os
    import subprocess
    import sys
    from pathlib import Path

    env = {k: v for k, v in os.environ.items() if k != "ENABLE_CONTACT_FORM"}
    env["ENABLE_CONTACT_FORM"] = enabled or "false"
    if enabled is None:
        assert type(get_settings()).model_fields["ENABLE_CONTACT_FORM"].default is False
    code = "from app.main import app; print('/api/v1/contact' in app.openapi()['paths'])"
    result = subprocess.run(
        [sys.executable, "-c", code], cwd=Path(__file__).parents[1], env=env, capture_output=True, text=True
    )
    assert result.stdout.strip() == expected, result.stderr[-500:]
