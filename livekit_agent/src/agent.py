"""LiveKit Cloud voice agent using official Google plugin (`livekit-plugins-google`).

Architecture:
Flutter Android -> LiveKit Cloud (WebRTC/Opus SFU) -> LiveKit Agent (Python)
-> Official Google Plugin (RealtimeModel) -> Gemini Developer API
-> `gemini-4-live` OR `gemini-3.8-live` exclusively.
"""

from __future__ import annotations

import json
import logging
import os
from typing import Any

from dotenv import load_dotenv
from livekit.agents import (
    Agent,
    AgentServer,
    AgentSession,
    CloseEvent,
    ErrorEvent,
    JobContext,
    cli,
)
from livekit.plugins import google

from .model_config import (
    AgentSessionDispatchConfig,
    ModelConfigError,
    build_realtime_model_kwargs,
    get_model_capabilities,
    parse_session_dispatch_config,
    sanitize_log_text,
)

load_dotenv()

logger = logging.getLogger("live_assistant.agent")
AGENT_NAME = os.environ.get("LIVEKIT_AGENT_NAME", "live-assistant-gemini").strip() or "live-assistant-gemini"

server = AgentServer()


async def _notify_client_error(ctx: JobContext, message: str, *, code: str) -> None:
    """Sends a sanitized error payload to connected participants on topic `lk.agent.error`."""
    safe_msg = sanitize_log_text(message)
    payload = json.dumps({"code": code, "message": safe_msg}, ensure_ascii=False)
    try:
        local = ctx.room.local_participant
        if local is not None:
            await local.send_text(payload, topic="lk.agent.error")
    except Exception:
        logger.debug("Impossible d'envoyer lk.agent.error (room déjà fermée).")


def create_realtime_model(
    config: AgentSessionDispatchConfig,
) -> google.realtime.RealtimeModel:
    """Instantiates the official Google plugin RealtimeModel with strict validation."""
    kwargs = build_realtime_model_kwargs(config)
    return google.realtime.RealtimeModel(**kwargs)


@server.rtc_session(agent_name=AGENT_NAME)
async def entrypoint(ctx: JobContext) -> None:
    """Handles a dispatched LiveKit Cloud voice session."""
    raw_metadata = getattr(ctx.job, "metadata", None)

    try:
        config = parse_session_dispatch_config(raw_metadata)
        caps = get_model_capabilities(config.model)
    except ModelConfigError as exc:
        logger.error("Session dispatch rejected: %s", sanitize_log_text(str(exc)))
        await ctx.connect()
        await _notify_client_error(ctx, str(exc), code="MODEL_NOT_ALLOWED")
        ctx.shutdown(reason=f"Rejected dispatch: {sanitize_log_text(str(exc))}")
        return

    logger.info(
        "Starting LiveKit session: room=%s model=%s voice=%s lang=%s developer_api=%s context_update=%s",
        ctx.room.name,
        config.model,
        config.voice,
        config.language,
        not caps.use_vertexai,
        caps.supports_context_update,
    )

    try:
        realtime_model = create_realtime_model(config)
    except ModelConfigError as exc:
        logger.error("Google API config error: %s", sanitize_log_text(str(exc)))
        await ctx.connect()
        await _notify_client_error(ctx, str(exc), code="CONFIG_ERROR")
        ctx.shutdown(reason="Configuration error")
        return
    except Exception as exc:
        logger.exception("Failed to initialize Google RealtimeModel")
        await ctx.connect()
        await _notify_client_error(
            ctx,
            f"Initialisation Gemini impossible ({type(exc).__name__}).",
            code="INIT_ERROR",
        )
        ctx.shutdown(reason="RealtimeModel init failure")
        return

    session = AgentSession(
        llm=realtime_model,
    )

    @session.on("error")
    def _on_session_error(event: ErrorEvent) -> None:
        err = event.error
        recoverable = bool(getattr(err, "recoverable", False))
        logger.warning(
            "AgentSession error (recoverable=%s): %s",
            recoverable,
            sanitize_log_text(repr(err)),
        )
        if not recoverable:
            ctx.create_task(
                _notify_client_error(
                    ctx,
                    f"Erreur Gemini/LiveKit : {sanitize_log_text(str(err))}",
                    code="SESSION_ERROR",
                )
            )

    @session.on("close")
    def _on_session_close(event: CloseEvent) -> None:
        logger.info(
            "AgentSession closed: reason=%s error=%s",
            getattr(event, "reason", "unknown"),
            sanitize_log_text(str(getattr(event, "error", None))),
        )

    async def _cleanup_on_shutdown() -> None:
        logger.info("Shutting down LiveKit agent session for room=%s", ctx.room.name)
        try:
            await session.aclose()
        except Exception:
            logger.debug("Session already closed during shutdown.")

    ctx.add_shutdown_callback(_cleanup_on_shutdown)

    await ctx.connect()

    agent = Agent(instructions=config.instructions)
    await session.start(
        room=ctx.room,
        agent=agent,
    )


if __name__ == "__main__":
    cli.run_app(server)
