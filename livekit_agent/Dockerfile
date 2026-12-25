# syntax=docker/dockerfile:1
ARG PYTHON_VERSION=3.12
FROM python:${PYTHON_VERSION}-slim AS base

ENV PYTHONUNBUFFERED=1
ENV UV_LINK_MODE=copy

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

RUN adduser --disabled-password --gecos "" --home "/app" --shell /sbin/nologin --uid 10001 appuser

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    gcc \
    g++ \
    python3-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Copy dependency specification first for layer caching.
# Note: generate uv.lock locally via `uv lock` before `lk agent create`.
COPY --chown=appuser:appuser pyproject.toml uv.lock* ./

USER appuser

RUN if [ -f uv.lock ]; then \
      uv sync --frozen --no-cache --no-dev; \
    else \
      uv sync --no-cache --no-dev; \
    fi

ENV PATH="/app/.venv/bin:${PATH}"

COPY --chown=appuser:appuser src ./src
COPY --chown=appuser:appuser agent.py ./agent.py

# Pre-download plugin/VAD assets if required by the runtime.
RUN python agent.py download-files || true

CMD ["python", "agent.py", "start"]
