"""Starts LiteLLM's proxy app wrapped in the route allowlist (instead of the `litellm` CLI)."""

import os

import uvicorn

os.environ.setdefault("CONFIG_FILE_PATH", "/app/config.yaml")

from litellm.proxy.proxy_server import app  # noqa: E402  (reads CONFIG_FILE_PATH on import/startup)

from route_allowlist import RouteAllowlist  # noqa: E402

app.add_middleware(RouteAllowlist)

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=4000, log_level="info")
