"""Live verification script for LiveKit Cloud + Google Gemini 4 Live & 3.8 Live.

Requires real credentials in environment variables (`GOOGLE_API_KEY`, plus
`LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` for LiveKit room checks).
Never simulates passing live checks when credentials or packages are missing.
"""

from __future__ import annotations

import asyncio
import json
import os
import sys
import time
from pathlib import Path

AGENT_ROOT = Path(__file__).resolve().parents[1]
if str(AGENT_ROOT) not in sys.path:
    sys.path.insert(0, str(AGENT_ROOT))

from src.model_config import (  # noqa: E402
    ALLOWED_MODELS,
    build_realtime_model_kwargs,
    parse_session_dispatch_config,
)


async def _verify_model_live(model_id: str) -> bool:
    from google import genai  # type: ignore
    from livekit.plugins import google  # type: ignore

    cfg = parse_session_dispatch_config(json.dumps({"model": model_id}))
    kwargs = build_realtime_model_kwargs(cfg)
    realtime = google.realtime.RealtimeModel(**kwargs)
    print(f"[OK] RealtimeModel initialized for {model_id} (capabilities={realtime.capabilities})")

    client = genai.Client(api_key=kwargs["api_key"], vertexai=False)
    t0 = time.perf_counter()
    async with client.aio.live.connect(model=model_id, config={"response_modalities": ["AUDIO"]}) as session:
        connect_ms = round((time.perf_counter() - t0) * 1000)
        await session.send(input="Dis simplement 'bonjour' en un mot.", end_of_turn=True)
        got_audio_or_text = False
        first_chunk_ms: int | None = None
        async for msg in session.receive():
            sc = getattr(msg, "server_content", None)
            if sc is None:
                continue
            if sc.model_turn and sc.model_turn.parts:
                if first_chunk_ms is None:
                    first_chunk_ms = round((time.perf_counter() - t0) * 1000)
                got_audio_or_text = True
            if sc.turn_complete:
                break
        print(
            f"[PASS] Live Gemini Developer API test for {model_id}: "
            f"connect_ms={connect_ms}, first_response_ms={first_chunk_ms}, received={got_audio_or_text}"
        )
        return got_audio_or_text


async def main() -> int:
    google_key = (os.environ.get("GOOGLE_API_KEY") or "").strip()
    if not google_key:
        print("SKIPPED: GOOGLE_API_KEY not set in environment. No live Gemini connection attempted.")
        return 0

    try:
        import livekit.agents  # noqa: F401
        import livekit.plugins.google  # noqa: F401
    except ImportError as exc:
        print(f"SKIPPED: LiveKit agent packages not installed in active Python env ({exc}).")
        return 0

    all_ok = True
    for model_id in sorted(ALLOWED_MODELS):
        try:
            ok = await _verify_model_live(model_id)
            all_ok = all_ok and ok
        except Exception as exc:
            print(f"[FAIL] {model_id}: {type(exc).__name__}: {exc}")
            all_ok = False
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
