"""Root CLI entrypoint wrapper for LiveKit Cloud (`python agent.py start`)."""

from livekit.agents import cli

from src.agent import server

if __name__ == "__main__":
    cli.run_app(server)
