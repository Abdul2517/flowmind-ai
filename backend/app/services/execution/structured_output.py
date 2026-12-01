"""Parse and validate structured JSON returned by an AI model.

Model output is untrusted. Later nodes branch on these values and save them, so
a missing field, wrong type or out-of-range value fails the node.
"""

import json
import math
from typing import Any

from app.core.exceptions import ConfigurationError, ExternalServiceError

_TYPES = {"string", "integer", "number", "boolean"}


def parse_json_object(text: str) -> dict[str, Any]:
    cleaned = text.strip()
    if cleaned.startswith("```"):
        cleaned = cleaned.split("\n", 1)[1] if "\n" in cleaned else ""
        cleaned = cleaned.rsplit("```", 1)[0]
    try:
        parsed = json.loads(cleaned)
    except json.JSONDecodeError as exc:
        raise ExternalServiceError("The AI response was not valid JSON.") from exc
    if not isinstance(parsed, dict):
        raise ExternalServiceError("The AI response was not a JSON object.")
    return parsed


def describe_fields(fields: dict[str, dict[str, Any]]) -> str:
    """Describe the required fields for the model's instructions."""
    lines = []
    for name, spec in fields.items():
        if not isinstance(spec, dict) or spec.get("type") not in _TYPES or name.startswith("_"):
            raise ConfigurationError(f"Invalid output field definition: '{name}'.")
        details = spec["type"]
        if "min" in spec or "max" in spec:
            details += f" from {spec.get('min', 'any')} to {spec.get('max', 'any')}"
        if spec.get("description"):
            details += f": {spec['description']}"
        lines.append(f'- "{name}" ({details})')
    return "\n".join(lines)


def validate_fields(data: dict[str, Any], fields: dict[str, dict[str, Any]]) -> dict[str, Any]:
    """Return only the declared fields, or raise if any of them is invalid."""
    result: dict[str, Any] = {}
    for name, spec in fields.items():
        if name not in data:
            raise ExternalServiceError(f"The AI response is missing '{name}'.")
        value = data[name]
        if not _matches(value, spec["type"]):
            raise ExternalServiceError(f"The AI response has an invalid type for '{name}'.")
        if spec["type"] in {"integer", "number"}:
            if ("min" in spec and value < spec["min"]) or ("max" in spec and value > spec["max"]):
                raise ExternalServiceError(f"The AI response has an out-of-range value for '{name}'.")
        result[name] = value
    return result


def _matches(value: Any, expected: str) -> bool:
    if expected == "string":
        return isinstance(value, str) and bool(value.strip())
    if expected == "boolean":
        return isinstance(value, bool)
    if isinstance(value, bool):  # bool is a subclass of int in Python
        return False
    if expected == "integer":
        return isinstance(value, int)
    return isinstance(value, (int, float)) and math.isfinite(value)
