"""Strict Gemini Live model whitelist & session dispatch configuration.

This module intentionally supports ONLY two Gemini Live models via the official
LiveKit Google plugin (`livekit.plugins.google.realtime.RealtimeModel`) over the
Gemini Developer API (`vertexai=False`, authenticated with `GOOGLE_API_KEY`):

1. `gemini-4-live`
2. `gemini-3.8-live`

No silent fallback to any other model (e.g. `gemini-live-1`,
`gemini-live-duplex-1`, `gemini-2.5-*`, `google/...` Inference IDs) is ever
permitted.
"""

from __future__ import annotations

import json
import os
import re
from dataclasses import dataclass
from typing import Any, Mapping

ALLOWED_MODELS: frozenset[str] = frozenset({
    "gemini-4-live",
    "gemini-3.8-live",
})

DEFAULT_MODEL = "gemini-4-live"
DEFAULT_VOICE = "Puck"
DEFAULT_LANGUAGE = "fr-FR"
MAX_INSTRUCTIONS_LENGTH = 16_000

ALLOWED_VOICES: frozenset[str] = frozenset({
    "Puck",
    "Charon",
    "Kore",
    "Fenrir",
    "Aoede",
    "Leda",
    "Orus",
    "Zephyr",
    "Fola",
})

DEFAULT_INSTRUCTIONS = (
    "Tu es mon assistant personnel. Tu communiques naturellement en "
    "français. Tu es intelligent, clair, précis et pédagogique. Tu adaptes "
    "tes réponses à la situation. Tu écoutes attentivement et me laisses "
    "t'interrompre. Tu ne prétends jamais avoir réalisé une action que tu "
    "n'as pas effectuée. Lorsque tu ignores une information, tu le dis "
    "honnêtement."
)

_ALLOWED_DISPATCH_KEYS: frozenset[str] = frozenset({
    "model",
    "voice",
    "language",
    "language_code",
    "instructions",
    "system_instruction",
})

_BCP47_RE = re.compile(r"^[a-zA-Z]{2,3}(?:-[a-zA-Z0-9]{2,8})*$")

_SECRET_PATTERNS = (
    re.compile(r"AIza[0-9A-Za-z\-_]{10,}"),
    re.compile(r"(Bearer\s+)[A-Za-z0-9._\-]+", re.IGNORECASE),
    re.compile(r"([?&](?:key|token|access_token)=)[^&\s]+", re.IGNORECASE),
)


class ModelConfigError(ValueError):
    """Raised when dispatch metadata, model ID, or API credentials are invalid."""


@dataclass(frozen=True)
class ModelCapabilities:
    """Verified capabilities in `livekit-plugins-google==1.9.7` (Developer API)."""

    model_id: str
    use_vertexai: bool
    supports_context_update: bool
    supports_background_reasoning: bool
    use_parameters_json_schema: bool
    allow_thinking_config: bool
    supports_session_resumption: bool
    supports_context_compression: bool


MODEL_CAPABILITIES: dict[str, ModelCapabilities] = {
    "gemini-4-live": ModelCapabilities(
        model_id="gemini-4-live",
        use_vertexai=False,
        supports_context_update=True,
        supports_background_reasoning=True,
        use_parameters_json_schema=False,
        allow_thinking_config=False,  # Omitted intentionally to keep both models clean & compatible
        supports_session_resumption=True,
        supports_context_compression=True,
    ),
    "gemini-3.8-live": ModelCapabilities(
        model_id="gemini-3.8-live",
        use_vertexai=False,
        supports_context_update=False,  # RealtimeModel._supports_context_update is False on Developer API
        supports_background_reasoning=False,
        use_parameters_json_schema=True,
        allow_thinking_config=False,  # thinking_level raises ValueError on Developer API
        supports_session_resumption=True,
        supports_context_compression=True,
    ),
}


@dataclass(frozen=True)
class AgentSessionDispatchConfig:
    """Validated per-session parameters derived from LiveKit dispatch metadata."""

    model: str
    voice: str = DEFAULT_VOICE
    language: str = DEFAULT_LANGUAGE
    instructions: str = DEFAULT_INSTRUCTIONS


def sanitize_log_text(text: str) -> str:
    """Redacts API keys, bearer tokens, or query secrets from log/error text."""
    safe = str(text)
    safe = _SECRET_PATTERNS[0].sub("[REDACTED_KEY]", safe)
    safe = _SECRET_PATTERNS[1].sub(r"\1[REDACTED]", safe)
    safe = _SECRET_PATTERNS[2].sub(r"\1[REDACTED]", safe)
    return safe[:400]


def validate_model_id(raw_model: Any) -> str:
    """Strictly validates that `raw_model` is in `ALLOWED_MODELS`.

    Never strips/translates LiveKit Inference prefixes like `google/gemini-4-live`
    or falls back to another model; invalid identifiers are rejected cleanly.
    """
    if not isinstance(raw_model, str):
        raise ModelConfigError(
            "Le paramètre 'model' doit être une chaîne non vide."
        )
    candidate = raw_model.strip()
    if candidate not in ALLOWED_MODELS:
        raise ModelConfigError(
            f"Modèle non autorisé '{sanitize_log_text(candidate)}'. "
            "Modèles exclusivement autorisés : gemini-4-live, gemini-3.8-live."
        )
    return candidate


def get_model_capabilities(model: str) -> ModelCapabilities:
    validated = validate_model_id(model)
    return MODEL_CAPABILITIES[validated]


def parse_session_dispatch_config(
    raw_metadata: str | bytes | Mapping[str, Any] | None,
    *,
    default_model: str = DEFAULT_MODEL,
) -> AgentSessionDispatchConfig:
    """Parses and strictly validates `ctx.job.metadata` for a dispatched session.

    - Empty/None metadata uses `default_model` (which must still be whitelisted).
    - Non-empty string must be valid JSON object.
    - Rejects unknown keys that could inject arbitrary RealtimeModel options.
    - Rejects any `model` outside `ALLOWED_MODELS` with `ModelConfigError`.
    """
    validate_model_id(default_model)

    if raw_metadata is None:
        return AgentSessionDispatchConfig(model=default_model)

    if isinstance(raw_metadata, bytes):
        raw_metadata = raw_metadata.decode("utf-8", errors="strict")

    if isinstance(raw_metadata, str):
        stripped = raw_metadata.strip()
        if not stripped:
            return AgentSessionDispatchConfig(model=default_model)
        try:
            payload = json.loads(stripped)
        except json.JSONDecodeError as exc:
            raise ModelConfigError("Métadonnées de session JSON invalides.") from exc
    elif isinstance(raw_metadata, Mapping):
        payload = dict(raw_metadata)
    else:
        raise ModelConfigError("Type de métadonnées de session non pris en charge.")

    if not isinstance(payload, dict):
        raise ModelConfigError("Les métadonnées de session doivent être un objet JSON.")

    unexpected_keys = set(payload.keys()) - _ALLOWED_DISPATCH_KEYS
    if unexpected_keys:
        raise ModelConfigError(
            f"Paramètres non autorisés dans les métadonnées : {sorted(unexpected_keys)}"
        )

    raw_model = payload.get("model", default_model)
    model = validate_model_id(raw_model)

    raw_voice = payload.get("voice", DEFAULT_VOICE)
    if not isinstance(raw_voice, str) or raw_voice.strip() not in ALLOWED_VOICES:
        raise ModelConfigError(
            f"Voix non autorisée : '{sanitize_log_text(str(raw_voice))}'."
        )
    voice = raw_voice.strip()

    raw_language = payload.get("language", payload.get("language_code", DEFAULT_LANGUAGE))
    if not isinstance(raw_language, str) or not _BCP47_RE.match(raw_language.strip()):
        raise ModelConfigError("Code langue BCP-47 invalide.")
    language = raw_language.strip()

    raw_instructions = payload.get(
        "instructions",
        payload.get("system_instruction", DEFAULT_INSTRUCTIONS),
    )
    if not isinstance(raw_instructions, str):
        raise ModelConfigError("Le champ 'instructions' doit être une chaîne.")
    instructions = raw_instructions.strip() or DEFAULT_INSTRUCTIONS
    if len(instructions) > MAX_INSTRUCTIONS_LENGTH:
        raise ModelConfigError(
            f"Instruction système trop longue (max {MAX_INSTRUCTIONS_LENGTH} caractères)."
        )

    return AgentSessionDispatchConfig(
        model=model,
        voice=voice,
        language=language,
        instructions=instructions,
    )


def resolve_google_api_key(environ: Mapping[str, str] | None = None) -> str:
    """Reads `GOOGLE_API_KEY` from environment, rejecting empty/Vertex configs."""
    env = environ if environ is not None else os.environ
    use_vertex = env.get("GOOGLE_GENAI_USE_VERTEXAI", "0").strip().lower()
    if use_vertex in {"1", "true", "yes"}:
        raise ModelConfigError(
            "GOOGLE_GENAI_USE_VERTEXAI ne doit pas être activé : "
            "les modèles gemini-4-live et gemini-3.8-live utilisent Gemini Developer API."
        )
    api_key = (env.get("GOOGLE_API_KEY") or "").strip()
    if not api_key:
        raise ModelConfigError(
            "Variable d'environnement GOOGLE_API_KEY manquante pour le plugin Google LiveKit."
        )
    return api_key


def build_realtime_model_kwargs(
    config: AgentSessionDispatchConfig,
    *,
    environ: Mapping[str, str] | None = None,
    types_module: Any = None,
) -> dict[str, Any]:
    """Builds validated kwargs for `livekit.plugins.google.realtime.RealtimeModel`.

    Key guarantees:
    - Enforces `ALLOWED_MODELS` whitelist.
    - Forces `vertexai=False` (Gemini Developer API for both models).
    - Reads `api_key` from `GOOGLE_API_KEY`.
    - Never injects `thinking_config`.
    - Configures `session_resumption`, `context_window_compression` (sliding window),
      and audio transcriptions.
    """
    validated_model = validate_model_id(config.model)
    api_key = resolve_google_api_key(environ)

    if types_module is None:
        from google.genai import types as types_module  # type: ignore[no-redef]

    return {
        "model": validated_model,
        "api_key": api_key,
        "vertexai": False,
        "voice": config.voice,
        "language": config.language,
        "instructions": config.instructions,
        "input_audio_transcription": types_module.AudioTranscriptionConfig(),
        "output_audio_transcription": types_module.AudioTranscriptionConfig(),
        "session_resumption": types_module.SessionResumptionConfig(),
        "context_window_compression": types_module.ContextWindowCompressionConfig(
            sliding_window=types_module.SlidingWindow(),
        ),
    }
