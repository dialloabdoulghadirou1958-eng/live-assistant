# Live Assistant — LiveKit Cloud Agent (Gemini 4 Live & Gemini 3.8 Live)

Python LiveKit Cloud voice agent using `livekit-agents[google]~=1.9.7` and the
official Google plugin (`google.realtime.RealtimeModel`) over the **Gemini
Developer API** (`vertexai=False`) with BYOK (`GOOGLE_API_KEY`).

## Supported Models (Strict Whitelist)

- `gemini-4-live`
- `gemini-3.8-live`

Any other model identifier (including `google/...` Inference IDs, `gemini-live-1`,
`gemini-live-duplex-1`, or `gemini-2.5-*`) is rejected cleanly via `ModelConfigError`
with zero silent fallback.

## Local Development

```bash
cd livekit_agent
uv sync
uv lock
cp .env.example .env
# Edit .env with LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET, GOOGLE_API_KEY
uv run python agent.py dev
```

## Unit & Live Verification Tests

```bash
python3 -m unittest discover -s tests -p "test_*.py"
# Live verification (requires GOOGLE_API_KEY):
uv run python scripts/verify_live_agent.py
```

## LiveKit Cloud Deployment

```bash
lk cloud auth
lk agent create
lk agent update-secrets --secrets GOOGLE_API_KEY="AIza..."
lk agent deploy
```
