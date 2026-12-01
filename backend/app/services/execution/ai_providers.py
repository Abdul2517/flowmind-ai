"""AI provider calls used by workflow nodes.

There is one small function per SDK. Groq uses the OpenAI-compatible API, so it
shares the OpenAI function. Model names come from settings. A missing key or a
failed request raises an error, and no path returns a made-up response.
"""

import logging

from app.core.config import Settings
from app.core.exceptions import ConfigurationError, ExternalServiceError

logger = logging.getLogger(__name__)

GROQ_BASE_URL = "https://api.groq.com/openai/v1"


async def call_ai_provider(
    provider: str | None,
    system_prompt: str,
    user_content: str,
    settings: Settings,
    *,
    json_mode: bool = False,
) -> str:
    name = provider or settings.DEFAULT_AI_PROVIDER
    if name == "groq":
        return await _call_openai_compatible(
            "Groq", settings.GROQ_API_KEY, "GROQ_API_KEY", settings.GROQ_MODEL, GROQ_BASE_URL,
            system_prompt, user_content, settings, json_mode,
        )
    if name == "openai":
        return await _call_openai_compatible(
            "OpenAI", settings.OPENAI_API_KEY, "OPENAI_API_KEY", settings.OPENAI_MODEL, None,
            system_prompt, user_content, settings, json_mode,
        )
    if name == "anthropic":
        return await _call_anthropic(system_prompt, user_content, settings)
    raise ConfigurationError(f"Unknown AI provider: '{name}'. Supported: groq, openai, anthropic.")


async def _call_openai_compatible(
    label: str,
    api_key: str | None,
    key_name: str,
    model: str,
    base_url: str | None,
    system_prompt: str,
    user_content: str,
    settings: Settings,
    json_mode: bool,
) -> str:
    if not api_key:
        raise ConfigurationError(f"{label} is not configured. Set {key_name} on the server.")
    from openai import AsyncOpenAI, OpenAIError

    options = {"response_format": {"type": "json_object"}} if json_mode else {}
    try:
        async with AsyncOpenAI(
            api_key=api_key, base_url=base_url, timeout=settings.AI_TIMEOUT_SECONDS, max_retries=1
        ) as client:
            response = await client.chat.completions.create(
                model=model,
                max_tokens=settings.AI_MAX_OUTPUT_TOKENS,
                messages=[
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": user_content},
                ],
                **options,
            )
    except OpenAIError as exc:
        # Provider errors can include account details, so keep them in the server logs.
        logger.warning("%s request failed: %s", label, exc)
        raise ExternalServiceError(f"The {label} request failed. Try again later.") from exc

    text = (response.choices[0].message.content or "") if response.choices else ""
    if not text.strip():
        raise ExternalServiceError(f"{label} returned an empty response.")
    return text


async def _call_anthropic(system_prompt: str, user_content: str, settings: Settings) -> str:
    if not settings.ANTHROPIC_API_KEY:
        raise ConfigurationError("Claude is not configured. Set ANTHROPIC_API_KEY on the server.")
    from anthropic import AnthropicError, AsyncAnthropic

    try:
        async with AsyncAnthropic(
            api_key=settings.ANTHROPIC_API_KEY, timeout=settings.AI_TIMEOUT_SECONDS, max_retries=1
        ) as client:
            response = await client.messages.create(
                model=settings.ANTHROPIC_MODEL,
                max_tokens=settings.AI_MAX_OUTPUT_TOKENS,
                system=system_prompt,
                messages=[{"role": "user", "content": user_content}],
            )
    except AnthropicError as exc:
        logger.warning("Claude request failed: %s", exc)
        raise ExternalServiceError("The Claude request failed. Try again later.") from exc

    text = "".join(block.text for block in response.content if hasattr(block, "text"))
    if not text.strip():
        raise ExternalServiceError("Claude returned an empty response.")
    return text
