"""Unit & contract tests for the LiveKit Cloud Gemini Live agent."""

from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

AGENT_ROOT = Path(__file__).resolve().parents[1]
if str(AGENT_ROOT) not in sys.path:
    sys.path.insert(0, str(AGENT_ROOT))

from src.model_config import (  # noqa: E402
    ALLOWED_MODELS,
    DEFAULT_INSTRUCTIONS,
    DEFAULT_MODEL,
    ModelConfigError,
    build_realtime_model_kwargs,
    get_model_capabilities,
    parse_session_dispatch_config,
    resolve_google_api_key,
    sanitize_log_text,
    validate_model_id,
)


class _FakeSlidingWindow:
    def __repr__(self) -> str:
        return "SlidingWindow()"


class _FakeContextWindowCompressionConfig:
    def __init__(self, *, sliding_window: object) -> None:
        self.sliding_window = sliding_window


class _FakeSessionResumptionConfig:
    def __init__(self, *, handle: str | None = None) -> None:
        self.handle = handle


class _FakeAudioTranscriptionConfig:
    pass


class _FakeTypesModule:
    SlidingWindow = _FakeSlidingWindow
    ContextWindowCompressionConfig = _FakeContextWindowCompressionConfig
    SessionResumptionConfig = _FakeSessionResumptionConfig
    AudioTranscriptionConfig = _FakeAudioTranscriptionConfig


class ModelWhitelistTests(unittest.TestCase):
    def test_allowed_models_contains_only_two_models(self) -> None:
        self.assertEqual(ALLOWED_MODELS, frozenset({"gemini-4-live", "gemini-3.8-live"}))
        self.assertEqual(DEFAULT_MODEL, "gemini-4-live")

    def test_accepts_only_exact_official_google_plugin_ids(self) -> None:
        self.assertEqual(validate_model_id("gemini-4-live"), "gemini-4-live")
        self.assertEqual(validate_model_id(" gemini-3.8-live "), "gemini-3.8-live")

    def test_rejects_inference_prefixed_and_legacy_models_without_fallback(self) -> None:
        rejected = [
            "google/gemini-4-live",
            "google/gemini-3.8-live",
            "gemini-live-1",
            "gemini-live-duplex-1",
            "gemini-3.8-live-extended-thinking",
            "gemini-2.5-flash-native-audio-preview-12-2025",
            "gemini-live-2.5-flash-native-audio",
            "gpt-realtime",
            "",
            "   ",
            None,
            123,
        ]
        for candidate in rejected:
            with self.subTest(candidate=candidate):
                with self.assertRaises(ModelConfigError):
                    validate_model_id(candidate)


class DispatchMetadataTests(unittest.TestCase):
    def test_empty_metadata_uses_default_whitelisted_model(self) -> None:
        cfg = parse_session_dispatch_config(None)
        self.assertEqual(cfg.model, "gemini-4-live")
        self.assertEqual(cfg.voice, "Puck")
        self.assertEqual(cfg.language, "fr-FR")
        self.assertEqual(cfg.instructions, DEFAULT_INSTRUCTIONS)

        cfg_blank = parse_session_dispatch_config("   ")
        self.assertEqual(cfg_blank.model, "gemini-4-live")

    def test_valid_json_metadata_parses_both_models(self) -> None:
        for model in ("gemini-4-live", "gemini-3.8-live"):
            raw = json.dumps({
                "model": model,
                "voice": "Kore",
                "language": "fr-CA",
                "instructions": "Réponds brièvement.",
            })
            cfg = parse_session_dispatch_config(raw)
            self.assertEqual(cfg.model, model)
            self.assertEqual(cfg.voice, "Kore")
            self.assertEqual(cfg.language, "fr-CA")
            self.assertEqual(cfg.instructions, "Réponds brièvement.")

    def test_rejects_disallowed_model_and_arbitrary_fields(self) -> None:
        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config(json.dumps({"model": "gemini-live-1"}))

        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config(json.dumps({"model": "google/gemini-4-live"}))

        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config(
                json.dumps({"model": "gemini-4-live", "thinking_config": {"thinking_budget": 1024}})
            )

        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config(
                json.dumps({"model": "gemini-4-live", "vertexai": True})
            )

        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config("{not-valid-json")

    def test_rejects_invalid_voice_or_language_or_oversized_instructions(self) -> None:
        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config(json.dumps({"model": "gemini-4-live", "voice": "UnknownVoice"}))

        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config(json.dumps({"model": "gemini-4-live", "language": "bad lang!"}))

        with self.assertRaises(ModelConfigError):
            parse_session_dispatch_config(
                json.dumps({"model": "gemini-4-live", "instructions": "x" * 20_000})
            )


class GooglePluginConfigTests(unittest.TestCase):
    def test_requires_google_api_key_and_rejects_vertexai(self) -> None:
        with self.assertRaises(ModelConfigError):
            resolve_google_api_key({})

        with self.assertRaises(ModelConfigError):
            resolve_google_api_key({"GOOGLE_API_KEY": "AIzaFake", "GOOGLE_GENAI_USE_VERTEXAI": "1"})

        self.assertEqual(resolve_google_api_key({"GOOGLE_API_KEY": "  AIzaTestKey123  "}), "AIzaTestKey123")

    def test_build_realtime_model_kwargs_uses_developer_api_and_omits_thinking_config(self) -> None:
        for model in ("gemini-4-live", "gemini-3.8-live"):
            cfg = parse_session_dispatch_config(json.dumps({"model": model}))
            kwargs = build_realtime_model_kwargs(
                cfg,
                environ={"GOOGLE_API_KEY": "AIzaTestKey1234567890"},
                types_module=_FakeTypesModule,
            )
            self.assertEqual(kwargs["model"], model)
            self.assertFalse(kwargs["vertexai"])
            self.assertEqual(kwargs["api_key"], "AIzaTestKey1234567890")
            self.assertNotIn("thinking_config", kwargs)
            self.assertIsInstance(kwargs["session_resumption"], _FakeSessionResumptionConfig)
            self.assertIsInstance(kwargs["context_window_compression"], _FakeContextWindowCompressionConfig)
            self.assertIsInstance(kwargs["input_audio_transcription"], _FakeAudioTranscriptionConfig)
            self.assertIsInstance(kwargs["output_audio_transcription"], _FakeAudioTranscriptionConfig)

    def test_model_specific_capabilities_document_real_differences(self) -> None:
        caps_4 = get_model_capabilities("gemini-4-live")
        caps_38 = get_model_capabilities("gemini-3.8-live")

        self.assertFalse(caps_4.use_vertexai)
        self.assertFalse(caps_38.use_vertexai)
        self.assertTrue(caps_4.supports_context_update)
        self.assertFalse(caps_38.supports_context_update)
        self.assertTrue(caps_4.supports_background_reasoning)
        self.assertFalse(caps_38.supports_background_reasoning)
        self.assertFalse(caps_4.allow_thinking_config)
        self.assertFalse(caps_38.allow_thinking_config)

    def test_sanitize_log_text_redacts_api_keys_and_tokens(self) -> None:
        raw = "Upstream error for key AIzaSySecretKey1234567890 with Bearer secret.jwt.token and ?access_token=abc"
        safe = sanitize_log_text(raw)
        self.assertNotIn("AIzaSySecretKey1234567890", safe)
        self.assertNotIn("secret.jwt.token", safe)
        self.assertNotIn("abc", safe)
        self.assertIn("[REDACTED", safe)


if __name__ == "__main__":
    unittest.main()
