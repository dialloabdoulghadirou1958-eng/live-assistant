"""Lifecycle & error-handling tests for `src.agent` without network calls."""

from __future__ import annotations

import asyncio
import importlib
import json
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import patch

AGENT_ROOT = Path(__file__).resolve().parents[1]
if str(AGENT_ROOT) not in sys.path:
    sys.path.insert(0, str(AGENT_ROOT))


class _FakeLocalParticipant:
    def __init__(self) -> None:
        self.sent_texts: list[tuple[str, str | None]] = []

    async def send_text(self, text: str, *, topic: str | None = None) -> None:
        self.sent_texts.append((text, topic))


class _FakeRoom:
    def __init__(self, name: str = "live-assistant-test") -> None:
        self.name = name
        self.local_participant = _FakeLocalParticipant()


class _FakeJobContext:
    def __init__(self, metadata: str | None) -> None:
        self.job = types.SimpleNamespace(metadata=metadata)
        self.room = _FakeRoom()
        self.connected = False
        self.shutdown_reason: str | None = None
        self.shutdown_callbacks: list[object] = []
        self.tasks: list[object] = []

    async def connect(self) -> None:
        self.connected = True

    def shutdown(self, *, reason: str = "") -> None:
        self.shutdown_reason = reason

    def add_shutdown_callback(self, cb: object) -> None:
        self.shutdown_callbacks.append(cb)

    def create_task(self, coro: object) -> object:
        self.tasks.append(coro)
        return asyncio.ensure_future(coro)


class _FakeAgent:
    def __init__(self, *, instructions: str) -> None:
        self.instructions = instructions


class _FakeAgentSession:
    created_instances: list["_FakeAgentSession"] = []

    def __init__(self, *, llm: object) -> None:
        self.llm = llm
        self.handlers: dict[str, list[object]] = {}
        self.started_room: object | None = None
        self.started_agent: object | None = None
        self.closed = False
        _FakeAgentSession.created_instances.append(self)

    def on(self, event_name: str):
        def _decorator(fn):
            self.handlers.setdefault(event_name, []).append(fn)
            return fn

        return _decorator

    async def start(self, *, room: object, agent: object) -> None:
        self.started_room = room
        self.started_agent = agent

    async def aclose(self) -> None:
        self.closed = True


class _FakeAgentServer:
    def rtc_session(self, *, agent_name: str = ""):
        def _decorator(fn):
            return fn

        return _decorator


def _install_fake_livekit_modules() -> dict[str, object]:
    livekit_mod = types.ModuleType("livekit")
    agents_mod = types.ModuleType("livekit.agents")
    plugins_mod = types.ModuleType("livekit.plugins")
    google_mod = types.ModuleType("livekit.plugins.google")
    realtime_mod = types.ModuleType("livekit.plugins.google.realtime")
    dotenv_mod = types.ModuleType("dotenv")
    google_genai_mod = types.ModuleType("google")
    genai_submod = types.ModuleType("google.genai")
    genai_types_mod = types.ModuleType("google.genai.types")

    class _FakeRealtimeModel:
        def __init__(self, **kwargs: object) -> None:
            self.kwargs = kwargs

    class _FakeSlidingWindow:
        pass

    class _FakeContextWindowCompressionConfig:
        def __init__(self, **kwargs: object) -> None:
            self.kwargs = kwargs

    class _FakeSessionResumptionConfig:
        pass

    class _FakeAudioTranscriptionConfig:
        pass

    realtime_mod.RealtimeModel = _FakeRealtimeModel
    google_mod.realtime = realtime_mod
    plugins_mod.google = google_mod

    agents_mod.Agent = _FakeAgent
    agents_mod.AgentServer = _FakeAgentServer
    agents_mod.AgentSession = _FakeAgentSession
    agents_mod.CloseEvent = object
    agents_mod.ErrorEvent = object
    agents_mod.JobContext = _FakeJobContext
    agents_mod.cli = types.SimpleNamespace(run_app=lambda server: None)

    dotenv_mod.load_dotenv = lambda *a, **kw: False

    genai_types_mod.SlidingWindow = _FakeSlidingWindow
    genai_types_mod.ContextWindowCompressionConfig = _FakeContextWindowCompressionConfig
    genai_types_mod.SessionResumptionConfig = _FakeSessionResumptionConfig
    genai_types_mod.AudioTranscriptionConfig = _FakeAudioTranscriptionConfig
    genai_submod.types = genai_types_mod
    google_genai_mod.genai = genai_submod

    livekit_mod.agents = agents_mod
    livekit_mod.plugins = plugins_mod

    return {
        "dotenv": dotenv_mod,
        "google": google_genai_mod,
        "google.genai": genai_submod,
        "google.genai.types": genai_types_mod,
        "livekit": livekit_mod,
        "livekit.agents": agents_mod,
        "livekit.plugins": plugins_mod,
        "livekit.plugins.google": google_mod,
        "livekit.plugins.google.realtime": realtime_mod,
    }


class AgentEntrypointTests(unittest.TestCase):
    def setUp(self) -> None:
        _FakeAgentSession.created_instances.clear()

    def _load_agent_module(self):
        fake_modules = _install_fake_livekit_modules()
        with patch.dict(sys.modules, fake_modules):
            if "src.agent" in sys.modules:
                return importlib.reload(sys.modules["src.agent"])
            return importlib.import_module("src.agent")

    def test_entrypoint_rejects_disallowed_model_and_notifies_client(self) -> None:
        with patch.dict(sys.modules, _install_fake_livekit_modules()):
            agent_mod = self._load_agent_module()
            ctx = _FakeJobContext(json.dumps({"model": "gemini-live-1"}))

            asyncio.run(agent_mod.entrypoint(ctx))

            self.assertTrue(ctx.connected)
            self.assertIsNotNone(ctx.shutdown_reason)
            self.assertEqual(len(ctx.room.local_participant.sent_texts), 1)
            payload, topic = ctx.room.local_participant.sent_texts[0]
            self.assertEqual(topic, "lk.agent.error")
            decoded = json.loads(payload)
            self.assertEqual(decoded["code"], "MODEL_NOT_ALLOWED")

    def test_entrypoint_reports_missing_google_api_key_cleanly(self) -> None:
        with patch.dict(sys.modules, _install_fake_livekit_modules()):
            agent_mod = self._load_agent_module()
            ctx = _FakeJobContext(json.dumps({"model": "gemini-4-live"}))

            with patch.dict("os.environ", {}, clear=True):
                asyncio.run(agent_mod.entrypoint(ctx))

            self.assertTrue(ctx.connected)
            self.assertEqual(ctx.shutdown_reason, "Configuration error")
            payload, topic = ctx.room.local_participant.sent_texts[0]
            self.assertEqual(topic, "lk.agent.error")
            self.assertEqual(json.loads(payload)["code"], "CONFIG_ERROR")

    def test_entrypoint_starts_session_and_registers_shutdown_cleanup(self) -> None:
        with patch.dict(sys.modules, _install_fake_livekit_modules()):
            agent_mod = self._load_agent_module()
            ctx = _FakeJobContext(
                json.dumps({
                    "model": "gemini-3.8-live",
                    "voice": "Kore",
                    "language": "fr-FR",
                    "instructions": "Sois concis.",
                })
            )

            with patch.dict("os.environ", {"GOOGLE_API_KEY": "AIzaTestKey1234567890"}, clear=True):
                asyncio.run(agent_mod.entrypoint(ctx))

            self.assertTrue(ctx.connected)
            self.assertIsNone(ctx.shutdown_reason)
            self.assertEqual(len(_FakeAgentSession.created_instances), 1)
            session = _FakeAgentSession.created_instances[0]
            self.assertIs(session.started_room, ctx.room)
            self.assertEqual(session.started_agent.instructions, "Sois concis.")
            self.assertEqual(len(ctx.shutdown_callbacks), 1)

            asyncio.run(ctx.shutdown_callbacks[0]())
            self.assertTrue(session.closed)


if __name__ == "__main__":
    unittest.main()
