"""ASGI allowlist: only the routes this proxy is meant to serve are reachable.

LiteLLM also ships admin and info routes (/model/info, /settings, /routes, /ui, ...). With no master key
they would be open to every caller, so everything outside ALLOWED is answered with 404.
"""

import json

ALLOWED = (
    "/v1/",                         # OpenAI-style API: chat completions, models
    "/chat/completions",
    "/models",
    "/health/liveliness",           # container healthcheck (not /health: it calls every upstream model)
    "/health/readiness",
    "/api/v1/knowledge-base/",      # document upload (pass-through)
    "/uni/",                        # any other uni endpoint (pass-through)
)

_BODY = json.dumps({"error": {"message": "Not found", "code": "404"}}).encode()


class RouteAllowlist:
    def __init__(self, app, allowed=ALLOWED):
        self.app = app
        self.allowed = tuple(allowed)

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http" and not scope["path"].startswith(self.allowed):
            await send({"type": "http.response.start", "status": 404,
                        "headers": [(b"content-type", b"application/json"),
                                    (b"content-length", str(len(_BODY)).encode())]})
            await send({"type": "http.response.body", "body": _BODY})
            return
        await self.app(scope, receive, send)
