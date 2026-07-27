"""
AI provider abstraction for executor nodes.

Design decision: one thin function per provider, not a class hierarchy â€”
there are only two real operations executors need ("send a prompt, get text
back"), and a full Strategy-pattern class hierarchy would be over-engineering
for two branches. If a third provider or a genuinely different operation
shape appears, that's when promoting this to a proper interface earns its
complexity.

Every provider path is honest about missing configuration: no fallback to
a mocked/fake response. An AI node with no key configured is a real failure
a workflow author needs to see, not something to paper over.
"""

from app.core.config import Settings
from app.core.exceptions import ConfigurationError


async def call_ai_provider(provider: str, system_prompt: str, user_content: str, settings: Settings) -> str:
    if provider == "openai":
        return await _call_openai(system_prompt, user_content, settings)
    if provider == "anthropic":
        return await _call_anthropic(system_prompt, user_content, settings)
    raise ConfigurationError(f"Unknown AI provider: '{provider}'. Supported: openai, anthropic.")


async def _call_openai(system_prompt: str, user_content: str, settings: Settings) -> str:
    if not settings.OPENAI_API_KEY:
        raise ConfigurationError(
            "OpenAI is not configured for this workspace. Add an OPENAI_API_KEY to enable this node."
        )
    from openai import AsyncOpenAI

    client = AsyncOpenAI(api_key=settings.OPENAI_API_KEY)
    response = await client.chat.completions.create(
        model="gpt-4o-mini",
        messages=[
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_content},
        ],
    )
    return response.choices[0].message.content or ""


async def _call_anthropic(system_prompt: str, user_content: str, settings: Settings) -> str:
    if not settings.ANTHROPIC_API_KEY:
        raise ConfigurationError(
            "Claude is not configured for this workspace. Add an ANTHROPIC_API_KEY to enable this node."
        )
    from anthropic import AsyncAnthropic

    client = AsyncAnthropic(api_key=settings.ANTHROPIC_API_KEY)
    response = await client.messages.create(
        model="claude-3-5-sonnet-20241022",
        max_tokens=1024,
        system=system_prompt,
        messages=[{"role": "user", "content": user_content}],
    )
    return "".join(block.text for block in response.content if hasattr(block, "text"))

